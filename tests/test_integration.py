"""End-to-end SQL + HTTP tests. Each run creates and drops only a new test schema."""

import os
import subprocess
import unittest
from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from pathlib import Path
from threading import Barrier
from uuid import uuid4

import pymysql
from fastapi.testclient import TestClient

from app import db
from app.main import app

ROOT = Path(__file__).resolve().parents[1]
TEST_NAME = "CardWatchTest_" + uuid4().hex
API = TestClient(app)


def mysql(sql):
    env = dict(os.environ, MYSQL_PWD=os.environ["DB_PASSWORD"])
    return subprocess.run(
        [
            "mysql",
            "--protocol=TCP",
            "--host",
            env.get("DB_HOST", "127.0.0.1"),
            "--port",
            env.get("DB_PORT", "3306"),
            "--user",
            env["DB_USER"],
            "--default-character-set=utf8mb4",
            "--batch",
        ],
        input=sql,
        text=True,
        env=env,
        capture_output=True,
        check=True,
    ).stdout


def run(query, args=()):
    with db.cursor() as cur:
        cur.execute(query, args)
        return cur.fetchall() if cur.description else cur.lastrowid


def scalar(query, args=()):
    return next(iter(run(query, args)[0].values()))


def insert_card(limit=200000, customer=1):
    return run(
        """INSERT INTO Cards(customer_id,last4,issued_date,expiry_date,credit_limit,available_limit)
                 VALUES(%s,'5555','2020-01-01','2099-12-31',%s,%s)""",
        (customer, limit, limit),
    )


def pay(card, key, amount=100, at=None, merchant=1, fail=False):
    run(
        "CALL ProcessTransaction(%s,%s,%s,%s,%s,'Delhi','ONLINE',%s)",
        (card, key, merchant, amount, at, fail),
    )
    return run(
        """SELECT t.*, a.risk_score,a.alert_id FROM Transactions t
                  LEFT JOIN FraudAlerts a USING(transaction_id)
                  WHERE t.card_id=%s AND t.request_id=%s""",
        (card, key),
    )[0]


def signals(row):
    return {
        s["rule_code"]
        for s in run(
            "SELECT rule_code FROM TransactionSignals WHERE transaction_id=%s",
            (row["transaction_id"],),
        )
    }


def race(*actions):
    gate = Barrier(len(actions), timeout=8)

    def launch(action):
        gate.wait()
        return action()

    with ThreadPoolExecutor(len(actions)) as pool:
        return list(pool.map(launch, actions))


class Integration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        original = db.DATABASE
        # Reserve the random name first. Never register cleanup for an existing DB.
        mysql(
            f"CREATE DATABASE `{TEST_NAME}` CHARACTER SET utf8mb4 COLLATE utf8mb4_0900_ai_ci;"
        )
        cls.addClassCleanup(mysql, f"DROP DATABASE `{TEST_NAME}`;")
        db.DATABASE = TEST_NAME
        cls.addClassCleanup(setattr, db, "DATABASE", original)
        for line in (ROOT / "sql" / "setup.sql").read_text().splitlines():
            if line.startswith("SOURCE "):
                script = (ROOT / line.split()[1]).read_text(encoding="utf-8")
                try:
                    mysql(script.replace(original, TEST_NAME))
                except subprocess.CalledProcessError as e:
                    raise RuntimeError(e.stderr) from e
        cls.seed = db.snapshot()
        mysql(
            (ROOT / "sql" / "analytics.sql")
            .read_text(encoding="utf-8")
            .replace(original, TEST_NAME)
        )

    def test_sql_walkthrough(self):
        script = (ROOT / "sql" / "walkthrough.sql").read_text(encoding="utf-8")
        report = mysql(script.replace("CreditCardFraudDemo", TEST_NAME))
        # A normal purchase, an over-limit decline and an approved alert.
        for expected in [
            "Metro Fuel|2490.00|SUCCESS|260000.00|257510.00|0|NO ALERT|SUCCESS",
            "Pixel Depot|295000.00|FAILED|210634.00|210634.00|100|OPEN|FAILED",
            "Nova Tickets|112400.00|SUCCESS|230360.00|117960.00|100|OPEN|SUCCESS",
        ]:
            self.assertIn(expected.replace("|", "\t"), report)
        self.assertEqual(report.count("\t115\t100\n"), 3)
        self.assertIn("idx_card_history\t2\ttransaction_time", report)

    def test_seed_and_reconciliation(self):
        events = self.seed["events"]
        self.assertEqual(len(events), 203)
        self.assertEqual(sum(t["review_status"] == "OPEN" for t in events), 19)
        self.assertEqual(sum(bool(t["alert_id"]) for t in events), 21)
        self.assertEqual(sum(t["status"] == "FAILED" for t in events), 11)
        for event in events:
            score = min(100, sum(s["points"] for s in event["signals"]))
            self.assertEqual(event["risk_score"] or 0, score)
        self.assertEqual(
            scalar(
                "SELECT COUNT(*) FROM Transactions t LEFT JOIN TransactionLogs l "
                "USING(transaction_id) WHERE l.action IS NULL OR l.action<>t.status"
            ),
            0,
        )
        self.assertFalse(
            run("""SELECT card_id FROM Cards c LEFT JOIN SuccessfulTransactions t USING(card_id)
              GROUP BY card_id,credit_limit,available_limit
              HAVING credit_limit-available_limit<>COALESCE(SUM(amount),0)""")
        )

    def test_customer_spend_excludes_failure(self):
        card = insert_card()
        before = run("CALL CustomerTotalSpending(1)")[0]["TotalSpent"]
        pay(card, "declined", 25000, fail=True)
        pay(card, "ok", "15.75")
        after = run("CALL CustomerTotalSpending(1)")[0]["TotalSpent"]
        self.assertEqual(str(after - before), "15.75")
        self.assertEqual(
            str(
                scalar(
                    "SELECT SUM(total_amount) FROM DailySummary WHERE card_id=%s",
                    (card,),
                )
            ),
            "15.75",
        )

    def test_high_value_and_limit_boundaries(self):
        card = insert_card("200000.01")
        self.assertIsNone(pay(card, "at", 100000)["alert_id"])
        above = pay(card, "above", "100000.01")
        self.assertEqual(signals(above), {"HIGH_VALUE"})
        self.assertEqual(above["status"], "SUCCESS")
        self.assertEqual(
            pay(card, "over", "0.01")["decline_reason"], "INSUFFICIENT_LIMIT"
        )
        self.assertEqual(
            scalar("SELECT available_limit FROM Cards WHERE card_id=%s", (card,)), 0
        )

    def test_block_and_expiry(self):
        self.assertEqual(pay(11, "blocked")["decline_reason"], "CARD_BLOCKED")
        card = insert_card()
        run("UPDATE Cards SET expiry_date='2021-01-02' WHERE card_id=%s", (card,))
        self.assertEqual(pay(card, "old")["decline_reason"], "OUTSIDE_VALIDITY")

    def test_velocity_inclusive_lower_edge(self):
        base = datetime(2025, 1, 1)
        for offset, expected in [(300, True), (301, False)]:
            card = insert_card()
            for i in range(3):
                pay(card, str(i), at=base + timedelta(seconds=i))
            fourth = pay(card, "test", at=base + timedelta(seconds=offset))
            self.assertEqual("VELOCITY" in signals(fourth), expected)

    def test_failure_cluster_and_isolation(self):
        card = insert_card()
        at = datetime(2025, 1, 1)
        for i in range(2):
            pay(card, str(i), at=at, fail=True)
        other = pay(insert_card(), "other", at=at, fail=True)
        self.assertEqual(signals(other), {"DECLINED"})
        third = pay(card, "third", at=at + timedelta(minutes=10), fail=True)
        self.assertEqual(signals(third), {"DECLINED", "FAILURE_BURST"})
        self.assertEqual(third["risk_score"], 55)
        later = pay(card, "later", at=at + timedelta(minutes=10, seconds=1), fail=True)
        self.assertNotIn("FAILURE_BURST", signals(later))

    def test_spike_evidence_and_score_cap(self):
        card = insert_card()
        for i in range(3):
            pay(card, str(i), amount=1250)
        hit = pay(card, "spike", amount=110000, merchant=8)
        self.assertEqual(
            signals(hit), {"HIGH_VALUE", "VELOCITY", "MERCHANT_RISK", "SPEND_SPIKE"}
        )
        self.assertEqual(hit["risk_score"], 100)

    def test_old_or_declined_activity_excluded_from_baseline(self):
        card = insert_card()
        at = datetime(2025, 2, 1)
        pay(card, "old", at=at - timedelta(days=31))
        for i in range(2):
            pay(card, str(i), at=at - timedelta(days=1))
        pay(card, "fail", 45000, at=at - timedelta(hours=1), fail=True)
        self.assertNotIn("SPEND_SPIKE", signals(pay(card, "now", 5000, at=at)))

    def test_backdated_and_invalid_payments_leave_no_rows(self):
        card = insert_card()
        pay(card, "valid", at=datetime(2025, 3, 1))
        for params in [
            {"at": datetime(2025, 1, 1)},
            {"amount": -1},
            {"merchant": 999999},
        ]:
            with self.assertRaises(pymysql.MySQLError):
                pay(card, "bad", **params)
        self.assertEqual(
            scalar("SELECT COUNT(*) FROM Transactions WHERE card_id=%s", (card,)), 1
        )

    def test_concurrent_retry_debits_once(self):
        card = insert_card(1000)
        results = race(*[lambda: pay(card, "same-key", 400) for _ in range(4)])
        self.assertEqual(len({r["transaction_id"] for r in results}), 1)
        self.assertEqual(
            scalar("SELECT available_limit FROM Cards WHERE card_id=%s", (card,)), 600
        )
        with self.assertRaisesRegex(pymysql.MySQLError, "reused"):
            pay(card, "same-key", 401)

    def test_racing_payments_cannot_overdraw(self):
        card = insert_card(1000)
        attempts = race(lambda: pay(card, "one", 700), lambda: pay(card, "two", 700))
        self.assertCountEqual([a["status"] for a in attempts], ["SUCCESS", "FAILED"])
        self.assertEqual(
            scalar("SELECT available_limit FROM Cards WHERE card_id=%s", (card,)), 300
        )

    def test_simultaneous_review_is_final(self):
        alert = pay(insert_card(), "review", merchant=8)["alert_id"]

        def decide(outcome):
            try:
                run("CALL ReviewAlert(%s,%s,'Analyst decision')", (alert, outcome))
                return "accepted"
            except pymysql.MySQLError as e:
                self.assertIn("already reviewed", str(e))
                return "conflict"

        self.assertCountEqual(
            race(lambda: decide("CLEARED"), lambda: decide("FRAUD")),
            ["accepted", "conflict"],
        )

    def test_api_validation_and_replay(self):
        body = {
            "card_id": insert_card(),
            "request_id": "demo-001",
            "merchant_id": 8,
            "amount": "125.50",
            "city": "Delhi",
            "payment_mode": "ONLINE",
        }
        url = "/api/transactions"
        for changes in [
            {"amount": 0},
            {"amount": "1.001"},
            {"city": " "},
            {"card_id": True},
            {"payment_mode": "OTHER"},
            {"status": "SUCCESS"},
        ]:
            self.assertEqual(API.post(url, json=body | changes).status_code, 422)
        self.assertEqual(
            API.post(
                url, json=body, headers={"Origin": "https://other.invalid"}
            ).status_code,
            403,
        )
        self.assertEqual(
            API.post(url, json=body | {"merchant_id": 999999}).status_code, 404
        )
        first = API.post(url, json=body)
        self.assertEqual(first.status_code, 200)
        self.assertEqual(first.json(), API.post(url, json=body).json())
        self.assertEqual(API.post(url, json=body | {"amount": 99}).status_code, 409)
        event = next(
            t
            for t in API.get("/api/dashboard").json()["events"]
            if t["transaction_id"] == first.json()["transaction_id"]
        )
        self.assertEqual(event["amount"], "125.50")
        self.assertFalse({"email", "request_id", "cvv", "card_number"} & event.keys())
        review_url = f"/api/alerts/{event['alert_id']}/review"
        decision = {"outcome": "CLEARED", "note": "Approved test"}
        self.assertEqual(API.post(review_url, json=decision).status_code, 200)
        self.assertEqual(API.post(review_url, json=decision).status_code, 409)

    def test_rollback_when_automation_fails(self):
        # Force an error after the limit update to exercise transaction rollback.
        card = insert_card()
        run("""CREATE TRIGGER RejectTestLog BEFORE INSERT ON TransactionLogs
               FOR EACH ROW SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT='Test log failure'""")
        try:
            with self.assertRaisesRegex(pymysql.MySQLError, "Test log failure"):
                pay(card, "rollback", amount=1000)
        finally:
            run("DROP TRIGGER RejectTestLog")
        self.assertEqual(
            scalar("SELECT available_limit FROM Cards WHERE card_id=%s", (card,)),
            200000,
        )
        self.assertEqual(
            scalar("SELECT COUNT(*) FROM Transactions WHERE card_id=%s", (card,)), 0
        )
