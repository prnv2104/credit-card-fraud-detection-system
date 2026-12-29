"""Small connection-per-request data access layer for the local demo."""

import os
from contextlib import contextmanager
from datetime import datetime
from decimal import Decimal

import pymysql
from pymysql.cursors import DictCursor

DATABASE = "CreditCardFraudDemo"


def connection():
    return pymysql.connect(
        host=os.getenv("DB_HOST", "127.0.0.1"),
        port=int(os.getenv("DB_PORT", "3306")),
        user=os.getenv("DB_USER", "review_app"),
        password=os.environ["DB_PASSWORD"],
        database=DATABASE,
        autocommit=True,
        charset="utf8mb4",
        cursorclass=DictCursor,
        connect_timeout=4,
        read_timeout=12,
        write_timeout=12,
    )


@contextmanager
def cursor():
    with connection() as conn, conn.cursor() as cur:
        yield cur


def rows(cur, query, args=()):
    cur.execute(query, args)
    result = list(cur.fetchall())
    # Preserve exact money values on the wire, and make the UTC convention explicit.
    for row in result:
        for name, value in row.items():
            if isinstance(value, Decimal):
                row[name] = str(value)
            elif isinstance(value, datetime):
                row[name] = value.isoformat() + "Z"
    return result


def snapshot():
    # For a small, synthetic portfolio, load the full history. No credentials or email.
    with cursor() as cur:
        cur.execute("START TRANSACTION WITH CONSISTENT SNAPSHOT, READ ONLY")
        events = rows(
            cur,
            """
            SELECT t.*,q.alert_id,q.risk_score,q.severity,q.review_status,q.note,q.reviewed_at
            FROM CustomerTransactions t LEFT JOIN ReviewQueue q USING(transaction_id)
            ORDER BY t.transaction_time DESC,t.transaction_id DESC
        """,
        )
        index = {t["transaction_id"]: t for t in events}
        for t in events:
            t["signals"] = []
        for s in rows(
            cur, "SELECT * FROM SignalDetails ORDER BY points DESC, rule_code"
        ):
            index[s.pop("transaction_id")]["signals"].append(s)
        result = {
            "events": events,
            "merchants": rows(
                cur, "SELECT * FROM MerchantDirectory ORDER BY merchant_id"
            ),
            "cards": rows(cur, "SELECT * FROM CustomerCardDetails ORDER BY card_id"),
            "rules": rows(
                cur, "SELECT * FROM FraudRules ORDER BY points DESC, rule_code"
            ),
        }
        cur.execute("COMMIT")
        return result


def submit(body):
    with cursor() as cur:
        cur.execute(
            "CALL ProcessTransaction(%s,%s,%s,%s,NULL,%s,%s,%s)",
            (
                body.card_id,
                body.request_id,
                body.merchant_id,
                body.amount,
                body.city,
                body.payment_mode,
                body.simulate_failure,
            ),
        )
        cur.execute(
            "SELECT transaction_id FROM Transactions WHERE card_id=%s AND request_id=%s",
            (body.card_id, body.request_id),
        )
        return cur.fetchone()


def review(alert_id, body):
    with cursor() as cur:
        cur.execute("CALL ReviewAlert(%s,%s,%s)", (alert_id, body.outcome, body.note))
    return {"alert_id": alert_id, "outcome": body.outcome}
