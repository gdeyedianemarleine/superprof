"""Smoke test against the local demo, Chromium via Playwright."""

import os
from playwright.sync_api import sync_playwright

with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    page = browser.new_page(viewport={"width": 1440, "height": 940})
    page.on("console", lambda m: print(m.text[:180]) if m.type == "error" else None)
    page.on("pageerror", lambda e: print(str(e)[:300]))
    page.on("response", lambda r: print(r.url, r.status) if r.status >= 400 else None)
    page.goto("http://127.0.0.1:3000")
    page.wait_for_timeout(4200)
    for width, height in [
        (1440, 940),
        (360, 800),
        (390, 844),
        (768, 1024),
        (1024, 768),
        (844, 390),
    ]:
        page.set_viewport_size({"width": width, "height": height})
        page.wait_for_timeout(500)
        page.screenshot(path=f"/tmp/minprof{width}.png")
    browser.close()
