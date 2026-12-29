"""Create a self-contained HTML snapshot of the unmodified synthetic seed."""

import json
from pathlib import Path

from app.db import snapshot


def main():
    data = snapshot()
    events = data["events"]
    if (
        len(events) != 203
        or sum(bool(t["alert_id"]) for t in events) != 21
        or sum(bool(t["note"]) for t in events) != 2
    ):
        raise SystemExit("Export expects a fresh synthetic seed. No file was written.")
    # No dynamic HTML from the database. Encode script delimiters even in JSON strings.
    encoded = json.dumps(data, ensure_ascii=True, separators=(",", ":")).replace(
        "<", "\\u003c"
    )
    folder = Path(__file__).resolve().parents[1] / "app" / "static"
    template = (folder / "index.html").read_text(encoding="utf-8")
    css = (folder / "style.css").read_text(encoding="utf-8")
    js = (folder / "app.js").read_text(encoding="utf-8")
    template = template.replace(
        '<link rel="stylesheet" href="/static/style.css">', f"<style>{css}</style>"
    )
    template = template.replace(
        '<script src="/static/app.js"></script>',
        f"<script>window.CARDWATCH_SAMPLE={encoded};\n{js}</script>",
    )
    Path("CardWatch.html").write_text(template, encoding="utf-8")


if __name__ == "__main__":
    main()
