"""Vérifier le catalogue dans la compilation Web locale, sans modifier les matières."""

import os

from playwright.sync_api import sync_playwright

base = "http://127.0.0.1:3000"
with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    context = browser.new_context(viewport={"width": 360, "height": 800})
    page = context.new_page()
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    headers = {"X-Minprof": "1"}
    result = context.request.post(
        base + "/api/v1/auth/demo",
        headers=headers,
        data={"account": 7, "role": "admin"},
    )
    assert result.ok, result.status
    try:
        with page.expect_response(
            base + "/api/v1/admin/subjects", timeout=45000
        ) as response:
            page.goto(base)
        assert response.value.ok and response.value.json()
        page.wait_for_timeout(1400)
        page.screenshot(path="/tmp/catalogue.png")
        page.locator("flt-semantics-placeholder").dispatch_event("click", timeout=5000)
        with page.expect_response("**/api/v1/admin/audit*", timeout=15000) as journal:
            page.get_by_role("button", name="Journal").click(timeout=10000)
        assert journal.value.ok and "items" in journal.value.json()
        page.wait_for_timeout(700)
        page.screenshot(path="/tmp/journal.png")
        assert not errors, errors
        print("Catalogue et journal chargés à 360 px")
    finally:
        context.request.post(base + "/api/v1/auth/logout", headers=headers, data={})
        browser.close()
