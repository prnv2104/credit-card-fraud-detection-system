"use strict";
const $ = (id) => document.getElementById(id);
const offline = Boolean(window.CARDWATCH_SAMPLE);
const escapeText = (value) =>
  String(value ?? "").replace(
    /[&<>"']/g,
    (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[c],
  );
const paths = {
  inbox: "M3 13l3-9h12l3 9v7H3z M3 13h5l2 3h4l2-3h5",
  card: "M3 5h18v14H3z M3 10h18 M7 15h3",
  sliders: "M3 6h5m4 0h9M3 12h11m4 0h3M3 18h4m4 0h10M8 4h4v4H8zM14 10h4v4h-4zM7 16h4v4H7z",
  plus: "M12 5v14M5 12h14",
  x: "M6 6l12 12M6 18L18 6",
  download: "M12 3v12m-5-5 5 5 5-5M4 15v5h16v-5",
  search: "M16 16l5 5M18 10.5a7.5 7.5 0 1 1-15 0 7.5 7.5 0 1 1 15 0",
  left: "M14 6l-6 6 6 6",
  right: "M10 6l6 6-6 6",
  alert: "M12 3 2 20h20L12 3z M12 9v4m0 3v.2",
  shield: "M12 2 3 6v6q0 6 9 10 9-4 9-10V6zM8 12l3 3 5-6",
  wallet: "M4 6h16v14H4V5l13-3v4M20 11h-6v4h6",
  arrow: "M4 12h16m-6-6 6 6-6 6",
};
function icon(name) {
  return `<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor"
      stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
    <path d="${paths[name]}"/></svg>`;
}
document.querySelectorAll("[data-icon]").forEach((el) => (el.innerHTML = icon(el.dataset.icon)));
const ruleText = {
  HIGH_VALUE: "Attempt above ₹1,00,000. The threshold is strict.",
  VELOCITY: "Four or more attempts on one card in five minutes, including this payment.",
  DECLINED: "Any declined payment, including a simulated failure or insufficient credit.",
  FAILURE_BURST: "The third or later decline on the same card in ten minutes.",
  SPEND_SPIKE:
    "At least ₹5,000 and at least 4× the mean of three or more approved payments in the previous 30 days.",
  MERCHANT_RISK: "The synthetic merchant directory marks the merchant as high risk.",
};
let data,
  selected,
  filtered = [],
  tab = "queue",
  state = "Open",
  sort = "risk_score";
let descending = true,
  page = 0,
  timer,
  pendingKey,
  ruleFilter = "";
const perPage = 8;
const nameOf = (t) => t.first_name + " " + t.last_name;
const dateOf = (date) =>
  new Date(date).toLocaleDateString("en-GB", { day: "numeric", month: "short", timeZone: "UTC" });
const timeOf = (t) => t.transaction_time.slice(11, 16);
const ref = (n) => "#" + String(n).padStart(4, "0");
const money = (n) =>
  "₹" +
  Number(n).toLocaleString("en-IN", {
    minimumFractionDigits: Number(n) % 1 ? 2 : 0,
    maximumFractionDigits: 2,
  });
const total = (items) =>
  items.reduce((sum, t) => sum + Math.round(Number(t.amount) * 100), 0) / 100;
const isOpen = (t) => t.review_status === "OPEN";
const isHigh = (t) => isOpen(t) && t.severity === "HIGH";
const success = (t) => t.status === "SUCCESS";
const severity = (t) => (t.severity || "").toLowerCase();
const reviewLabel = (t) =>
  ({ OPEN: "Open", FRAUD: "Confirmed fraud", CLEARED: "Cleared" })[t.review_status] || "No alert";
const notify = (text) => {
  clearTimeout(timer);
  $("toast").textContent = text;
  $("toast").hidden = false;
  timer = setTimeout(() => ($("toast").hidden = true), 4300);
};

async function request(url, body) {
  let response;
  try {
    response = await fetch(
      url,
      body
        ? {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify(body),
          }
        : {},
    );
  } catch {
    throw Error("Could not reach the local API. Check that the app is running.");
  }
  if (!response.ok) {
    const err = await response.json().catch(() => ({}));
    throw Error(
      typeof err.detail === "string" ? err.detail : "Please check the form and try again.",
    );
  }
  return response.json();
}

function spark(values, accent, id, days) {
  const max = Math.max(1, ...values);
  const points = values.map((v, i) => [
    2 + (i * 96) / Math.max(1, values.length - 1),
    32 - (28 * v) / max,
  ]);
  const line = points.map((p) => p.join(",")).join(" ");
  const last = points.at(-1);
  if (!last) return "";
  return `<svg class="spark" viewBox="0 0 101 38" aria-label="Daily totals" role="img">
    <title>${values.map((v, i) => dateOf(days[i]) + ": " + v).join(" · ")}</title>
    <defs><linearGradient id="s${id}" x1="0" x2="0" y1="0" y2="1">
      <stop offset="0%" stop-color="${accent}" stop-opacity=".18"/>
      <stop offset="100%" stop-color="${accent}" stop-opacity="0"/>
    </linearGradient></defs>
    <polygon points="2,37 ${line} ${last[0]},37" fill="url(#s${id})"/>
    <polyline points="${line}" fill="none" stroke="${accent}" stroke-width="2" stroke-linejoin="round"/>
    <circle cx="${last[0]}" cy="${last[1]}" r="2.5" fill="${accent}"/></svg>`;
}
function metrics() {
  const events = data.events;
  const days = [...new Set(events.map((t) => t.transaction_time.slice(0, 10)))].sort();
  const lastDays = days.slice(-7);
  const groups = lastDays.map((day) => events.filter((t) => t.transaction_time.startsWith(day)));
  const open = events.filter(isOpen),
    high = open.filter(isHigh),
    approved = events.filter(success);
  const firstYear = days[0]?.slice(0, 4),
    lastYear = days.at(-1)?.slice(0, 4);
  const dateRange = days.length
    ? dateOf(days[0]) +
      (firstYear !== lastYear ? " " + firstYear : "") +
      " – " +
      dateOf(days.at(-1)) +
      " " +
      lastYear
    : "No activity";
  $("period").textContent =
    dateRange +
    "  ·  " +
    (offline ? "Offline sample · Reviews reset on reload" : "Synthetic data · UTC");
  const tiles = [
    [
      "card",
      "Transactions",
      events.length,
      approved.length + " approved · " + (events.length - approved.length) + " declined",
      "#436abd",
      (a) => a.length,
    ],
    [
      "wallet",
      "Approved spend",
      money(total(approved)),
      "Excludes declines",
      "#068d7c",
      (a) => total(a.filter(success)),
    ],
    [
      "inbox",
      "Open alerts",
      open.length,
      events.filter((t) => t.alert_id && !isOpen(t)).length + " reviewed",
      "#ae680e",
      (a) => a.filter(isOpen).length,
    ],
    [
      "alert",
      "High priority",
      high.length,
      "Open · 50+ points",
      "#cd514b",
      (a) => a.filter(isHigh).length,
    ],
  ];
  $("metrics").innerHTML = tiles
    .map(
      ([symbol, label, value, hint, color, measure], i) => `
    <article class="metric" style="--accent:${color}">
      <div class="metricLabel"><i>${icon(symbol)}</i>${label}</div>
      <div class="between"><strong>${value}</strong>${spark(groups.map(measure), color, i, lastDays)}</div>
      <small>${hint}</small>
    </article>`,
    )
    .join("");
}
function updatePage() {
  $("heading").textContent = {
    queue: "Fraud review",
    events: "Transactions",
    rules: "Detection rules",
  }[tab];
  document
    .querySelectorAll("[data-tab]")
    .forEach((b) => b.setAttribute("aria-current", b.dataset.tab === tab ? "page" : "false"));
  $("rules").hidden = tab !== "rules";
  $("workspace").hidden = tab === "rules";
  $("export").hidden = tab === "rules";
  $("simulate").hidden = offline;
  $("mode").textContent = offline ? "Offline demo" : "Local demo";
  metrics();
  if (tab === "rules") {
    $("rules").innerHTML =
      data.rules
        .map(
          (r) => `<div class="rule"><h3>${escapeText(r.label)}</h3>
      <p>${ruleText[r.rule_code] || ""}</p><b>+${r.points} pts</b>
      <button data-rule="${escapeText(r.rule_code)}">${data.events.filter((t) => t.signals.some((s) => s.rule_code === r.rule_code)).length} hits →</button>
    </div>`,
        )
        .join("") +
      `<div class="decision"><h3>How to read a score</h3><p>Add the matched points, capped at 100. Low is 1–29, medium is 30–49 and high is 50–100. Scores prioritise review and are not probabilities. An alert does not automatically decline a payment.</p></div>`;
    return;
  }
  const states = tab === "queue" ? ["Open", "Reviewed", "All"] : ["All", "Approved", "Declined"];
  $("states").innerHTML = states
    .map(
      (s) =>
        `<button aria-pressed="${s === state}" data-state="${s}">${s}${s === "Open" ? `<span>${data.events.filter(isOpen).length}</span>` : ""}</button>`,
    )
    .join("");
  renderList();
}
function switchTab(next, focusId) {
  tab = next;
  state = tab === "queue" ? "Open" : "All";
  sort = tab === "queue" ? "risk_score" : "transaction_id";
  ruleFilter = "";
  $("risk").value = "";
  $("query").value = "";
  selected = data.events.find((t) => t.transaction_id === focusId);
  descending = true;
  page = 0;
  updatePage();
}
function matches(t) {
  if (tab === "queue" && !t.alert_id) return false;
  if ((state === "Open" && !isOpen(t)) || (state === "Reviewed" && isOpen(t))) return false;
  if ((state === "Approved" && !success(t)) || (state === "Declined" && success(t))) return false;
  if ($("risk").value && t.severity !== $("risk").value) return false;
  if (ruleFilter && !t.signals.some((s) => s.rule_code === ruleFilter)) return false;
  const haystack = [
    t.merchant_name,
    nameOf(t),
    t.last4,
    t.city,
    ref(t.transaction_id),
    t.alert_id ? ref(t.alert_id) : "",
    ...t.signals.map((s) => s.label),
  ]
    .join(" ")
    .toLowerCase();
  return haystack.includes($("query").value.trim().toLowerCase());
}
const colors = [
  ["#dbe9ff", "#275ba1"],
  ["#e9e3fa", "#6546a0"],
  ["#d8eee2", "#26734e"],
  ["#fae8dc", "#9d4f25"],
  ["#e1edf2", "#335d79"],
];
function makeRow(t) {
  const palette = colors[t.merchant_id % colors.length];
  const monogram = t.merchant_name
    .split(" ")
    .map((p) => p[0])
    .join("")
    .slice(0, 2);
  const label =
    tab === "events"
      ? success(t)
        ? "Approved"
        : "Declined"
      : isOpen(t)
        ? "•••• " + t.last4
        : reviewLabel(t);
  return `<button class="grid row" aria-pressed="${selected === t}" data-id="${t.transaction_id}">
    <span class="merchant"><span class="avatar" aria-hidden="true" style="background:${palette[0]};color:${palette[1]}">${escapeText(monogram)}</span>
      <span><b>${escapeText(t.merchant_name)}</b><small>${escapeText(label)}</small></span></span>
    <span class="number">${money(t.amount)}<small>${tab === "events" ? "•••• " + t.last4 : success(t) ? "Approved" : "Declined"}</small></span>
    <span class="risk ${severity(t)}" title="${t.severity || "No alert"}"><b>${t.risk_score || "–"}</b><i style="--score:${t.risk_score || 0}%"></i></span>
    <span class="clock">${timeOf(t)}<small>${dateOf(t.transaction_time)}</small></span>
  </button>`;
}
function renderList() {
  filtered = data.events.filter(matches).sort((a, b) => {
    const result =
      sort === "transaction_id"
        ? a.transaction_time.localeCompare(b.transaction_time)
        : Number(a[sort]) - Number(b[sort]);
    return (result || a.transaction_id - b.transaction_id) * (descending ? -1 : 1);
  });
  const start = page * perPage,
    visible = filtered.slice(start, start + perPage);
  if (!visible.includes(selected)) selected = visible[0];
  document.querySelectorAll("[data-sort]").forEach((el) => {
    const field = el.dataset.sort;
    el.classList.toggle("active", field === sort);
    el.textContent =
      { amount: "Amount", risk_score: "Risk", transaction_id: "Time (UTC)" }[field] +
      (sort === field ? (descending ? " ↓" : " ↑") : "");
  });
  const filterBadge = ruleFilter
    ? `<div class="filters"><b>${escapeText(data.rules.find((r) => r.rule_code === ruleFilter).label)}</b><button id="clearRule">Clear filter ×</button></div>`
    : "";
  $("rows").innerHTML =
    filterBadge +
    (visible.length ? visible.map(makeRow).join("") : '<p class="empty">No matching payments</p>');
  $("page").textContent = filtered.length
    ? `${start + 1}–${start + visible.length} of ${filtered.length} ${tab === "queue" ? "alerts" : "payments"}`
    : "0 results";
  $("prev").disabled = page === 0;
  $("next").disabled = start + perPage >= filtered.length;
  $("export").disabled = !filtered.length;
  showDetails();
}
function showDetails() {
  const t = selected;
  if (!t) {
    $("detail").innerHTML = '<p class="empty">Select a payment to inspect its details.</p>';
    return;
  }
  const info = [
    ["Cardholder", nameOf(t)],
    ["Card", "•••• " + t.last4],
    ["Location", t.city],
    ["Payment mode", t.payment_mode[0] + t.payment_mode.slice(1).toLowerCase()],
    [
      "Transaction",
      ref(t.transaction_id) + " · " + dateOf(t.transaction_time) + ", " + timeOf(t) + " UTC",
    ],
  ];
  const evidence = t.signals
    .map(
      (s) => `<div class="factor"><b>+${s.points}</b><strong>${escapeText(s.label)}</strong>
    <p>${escapeText(s.evidence)}</p></div>`,
    )
    .join("");
  const sum = t.signals.reduce((a, s) => a + s.points, 0);
  $("detail").innerHTML = `
    <div class="detailHead"><h2>${t.alert_id ? "Alert " + ref(t.alert_id) : "Payment " + ref(t.transaction_id)}</h2>
      <span class="pill ${isOpen(t) ? "open" : t.review_status === "FRAUD" ? "bad" : "ok"}">${reviewLabel(t)}</span></div>
    <div class="summary">
      <div class="between"><strong class="bigAmount">${money(t.amount)}</strong>
        <span class="pill ${success(t) ? "ok" : "bad"}">${success(t) ? "Approved" : "Declined"}</span></div>
      <h3>${escapeText(t.merchant_name)}</h3>
      <dl class="meta">${info.map(([k, v]) => `<dt>${k}</dt><dd>${escapeText(v)}</dd>`).join("")}</dl>
    </div>
    <div class="evidence"><div class="between"><h3>Risk factors</h3>
      <b class="${severity(t)}">${t.risk_score || 0} / 100</b></div>
      ${evidence || "<p>No rules matched this payment.</p>"}
      ${sum > 100 ? `<p style="margin-top:12px">${sum} points capped at 100.</p>` : ""}
    </div>
    ${
      isOpen(t)
        ? `<div class="decision"><button class="primary wide" id="decide">Review alert ${icon("arrow")}</button></div>`
        : t.note
          ? `<div class="decision"><h3>${reviewLabel(t)} · ${dateOf(t.reviewed_at)}</h3><p>${escapeText(t.note)}</p></div>`
          : ""
    }`;
}
function scrollDetail() {
  if (matchMedia("(max-width:980px)").matches) $("detail").scrollIntoView({ block: "start" });
}
function resetList() {
  page = 0;
  selected = null;
  renderList();
}
document
  .querySelectorAll("[data-tab]")
  .forEach((b) => (b.onclick = () => switchTab(b.dataset.tab)));
$("query").oninput = resetList;
$("risk").onchange = resetList;
$("states").onclick = (e) => {
  const button = e.target.closest("[data-state]");
  if (!button) return;
  state = button.dataset.state;
  page = 0;
  selected = null;
  updatePage();
};
$("rows").onclick = (e) => {
  if (e.target.id === "clearRule") {
    ruleFilter = "";
    resetList();
    return;
  }
  const button = e.target.closest("[data-id]");
  if (!button) return;
  selected = data.events.find((t) => t.transaction_id === Number(button.dataset.id));
  document
    .querySelectorAll(".row")
    .forEach((b) => b.setAttribute("aria-pressed", String(b === button)));
  showDetails();
  scrollDetail();
};
$("rules").onclick = (e) => {
  if (!e.target.dataset.rule) return;
  switchTab("queue");
  state = "All";
  ruleFilter = e.target.dataset.rule;
  updatePage();
};
document.querySelectorAll("[data-sort]").forEach(
  (b) =>
    (b.onclick = () => {
      descending = sort === b.dataset.sort ? !descending : true;
      sort = b.dataset.sort;
      resetList();
    }),
);
$("prev").onclick = () => {
  page--;
  renderList();
};
$("next").onclick = () => {
  page++;
  renderList();
};
document.querySelectorAll(".close").forEach((b) => (b.onclick = () => b.closest("dialog").close()));

$("export").onclick = () => {
  const cols = [
    "transaction_id",
    "transaction_time",
    "merchant_name",
    "last4",
    "amount",
    "status",
    "risk_score",
    "severity",
    "review_status",
    "rules",
  ];
  const cell = (v) =>
    '"' +
    String(v ?? "")
      .replace(/^[=+\-@\t\r]/, (c) => "'" + c)
      .replaceAll('"', '""') +
    '"';
  const csv = [
    cols.join(","),
    ...filtered.map((t) =>
      cols
        .map((k) => cell(k === "rules" ? t.signals.map((s) => s.rule_code).join("|") : t[k]))
        .join(","),
    ),
  ].join("\r\n");
  const url = URL.createObjectURL(new Blob([csv], { type: "text/csv;charset=utf-8;" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = `cardwatch-${tab}.csv`;
  link.click();
  setTimeout(() => URL.revokeObjectURL(url), 2000);
};

const paymentForm = $("paymentForm"),
  reviewForm = $("reviewForm");
function credit() {
  const c = data.cards.find((c) => c.card_id === Number(paymentForm.elements.card_id.value));
  $("credit").textContent = c
    ? `${money(c.available_limit)} available · ${c.card_status.toLowerCase()}`
    : "";
}
$("simulate").onclick = () => {
  paymentForm.reset();
  paymentForm.elements.card_id.innerHTML = data.cards
    .map((c) => `<option value="${c.card_id}">${escapeText(nameOf(c))} · •••• ${c.last4}</option>`)
    .join("");
  paymentForm.elements.merchant_id.innerHTML = data.merchants
    .map(
      (m) =>
        `<option value="${m.merchant_id}">${escapeText(m.merchant_name)} · ${m.risk_level.toLowerCase()} risk</option>`,
    )
    .join("");
  pendingKey = crypto.randomUUID();
  credit();
  paymentForm.querySelector(".problem").textContent = "";
  $("payment").showModal();
};
paymentForm.oninput = () => {
  pendingKey = crypto.randomUUID();
  credit();
};
$("detail").onclick = (e) => {
  if (!e.target.closest("#decide")) return;
  reviewForm.reset();
  $("reviewSummary").textContent =
    `Alert ${ref(selected.alert_id)} · ${selected.merchant_name} · ${money(selected.amount)}`;
  $("reviewHint").textContent = offline
    ? "Practice decision only. Reloading resets the sample."
    : "This decision is final. It does not change the card balance.";
  reviewForm.querySelector(".problem").textContent = "";
  $("review").showModal();
};
async function submitForm(form, callback) {
  const submit = form.querySelector('[type="submit"]');
  if (submit.disabled) return;
  submit.disabled = true;
  form.querySelector(".problem").textContent = "";
  try {
    await callback(Object.fromEntries(new FormData(form)));
    form.closest("dialog").close();
  } catch (err) {
    form.querySelector(".problem").textContent = err.message;
  } finally {
    submit.disabled = false;
  }
}
paymentForm.onsubmit = (e) => {
  e.preventDefault();
  submitForm(paymentForm, async (f) => {
    const result = await request("/api/transactions", {
      request_id: pendingKey,
      card_id: Number(f.card_id),
      merchant_id: Number(f.merchant_id),
      amount: f.amount,
      city: f.city,
      payment_mode: f.payment_mode,
      simulate_failure: !!f.fail,
    });
    data = await request("/api/dashboard");
    switchTab("events", result.transaction_id);
    const t = data.events.find((t) => t.transaction_id === result.transaction_id);
    if (selected !== t) {
      page = Math.floor(filtered.indexOf(t) / perPage);
      selected = t;
      renderList();
    }
    notify(
      `Payment ${ref(t.transaction_id)} · ${success(t) ? "Approved" : "Declined"} · ${t.risk_score || 0} risk points`,
    );
    scrollDetail();
  });
};
reviewForm.onsubmit = (e) => {
  e.preventDefault();
  submitForm(reviewForm, async (f) => {
    if (f.note.trim().length < 3)
      throw Error("Please enter a review note of at least three characters.");
    if (offline) {
      Object.assign(selected, {
        review_status: f.outcome,
        note: f.note.trim(),
        reviewed_at: new Date().toISOString(),
      });
    } else {
      await request(`/api/alerts/${selected.alert_id}/review`, f);
      data = await request("/api/dashboard");
    }
    const alert = ref(selected.alert_id);
    switchTab("queue");
    notify(`Alert ${alert} · ${f.outcome === "FRAUD" ? "Fraud confirmed" : "Cleared"}`);
    $("workspace").scrollIntoView({ block: "nearest" });
  });
};
(async () => {
  try {
    data = window.CARDWATCH_SAMPLE || (await request("/api/dashboard"));
    switchTab("queue");
  } catch (err) {
    $("period").textContent = "Could not load the portfolio";
    $("error").textContent = err.message;
    $("error").hidden = false;
    $("simulate").disabled = $("export").disabled = true;
    document.querySelectorAll("nav button").forEach((b) => (b.disabled = true));
  }
})();
