"""Exercise generated reports entirely from local files."""
import json
import os
from pathlib import Path
from playwright.sync_api import sync_playwright

base = Path(__file__).resolve().parents[1] / "build" / "bench"
results = json.loads((base / "text.json").read_text())
assert len(results["rows"]) == 300
assert len({r['id'] for r in results['rows']}) == 300
assert all(r["passed"] and r["actual"] == r["expected"] for r in results["rows"])
assert not any("transcript" in r or "text" in r for r in results["rows"])
with sync_playwright() as p:
    browser = p.chromium.launch(executable_path=os.environ.get("CHROMIUM_BIN"))
    for width in (380, 1200):
        page = browser.new_page(viewport={"width": width, "height": 800})
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        page.set_content((base / "text.html").read_text())
        assert page.get_by_role("heading", level=1, name="Transcript checks").count() == 1
        summary = page.get_by_role("table", name="Results by language")
        details = page.get_by_role("table", name="Individual checks")
        assert summary.get_by_role("columnheader").count() == 7
        assert summary.get_by_role("rowheader").count() == 3
        assert details.get_by_role("columnheader").count() == 5
        assert details.get_by_role("rowheader").count() == 300
        assert page.locator("#details tr").count() == 301
        assert "300 / 300" in page.locator("#stats").text_content()
        assert page.evaluate('document.body.scrollWidth <= innerWidth')
        page.locator("#language").select_option("hi")
        assert page.locator("#details tr").count() == 101
        page.locator("#group").select_option("consent")
        assert page.locator("#details tr").count() == 17
        page.locator("#miss").check()
        assert "No matching rows" in page.locator("#details").text_content()
        assert details.get_by_role("columnheader").count() == 5
        assert details.get_by_role("rowheader").count() == 0
        assert not errors, errors
        page.close()
    browser.close()
print("Passed report checks at both widths")
