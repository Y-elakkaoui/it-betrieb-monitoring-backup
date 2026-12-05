"""Bildschirmfoto einer Checkmk- oder Mailpit-Seite: python scripts/screenshots.py NAME PFAD_ODER_URL"""
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

CMK = "http://localhost:8080"
name, target = sys.argv[1], sys.argv[2]
out = Path(__file__).resolve().parent.parent / "screenshots" / f"{name}.png"
password = next(l.split("=", 1)[1].strip() for l in open(Path(__file__).resolve().parent.parent / ".env") if l.startswith("CMK_PASSWORD="))

with sync_playwright() as p:
    browser = p.chromium.launch()
    page = browser.new_page(viewport={"width": 1500, "height": 860}, locale="de-DE")
    if target.startswith("/cmk/"):
        page.goto(f"{CMK}/cmk/check_mk/login.py")
        page.fill("input[name=_username]", "cmkadmin")
        page.fill("input[name=_password]", password)
        page.click("input#_login")
        page.wait_for_load_state("networkidle")
        target = CMK + target
    page.goto(target)
    page.wait_for_load_state("networkidle")
    page.wait_for_timeout(2500)
    page.screenshot(path=str(out))
    browser.close()
print(f"      Bildschirmfoto: screenshots/{out.name}")
