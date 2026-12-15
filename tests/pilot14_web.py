"""Recette locale sur une base isolée. Position Grand-Lahou simulée par Chromium."""

import os
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3214"
API = BASE + "/api/v1/"
HEAD = {"X-Minprof": "1"}


def check(browser, admin):
    ctx = browser.new_context(
        viewport=dict(width=1280 if admin else 390, height=960),
        permissions=["geolocation"],
        geolocation=dict(latitude=5.13825, longitude=-5.02123, accuracy=10),
    )
    assert ctx.request.post(
        API + "auth/demo",
        headers=HEAD,
        data=dict(role="admin" if admin else "parent", account=7 if admin else 0),
    ).ok
    assert ctx.request.get(API + "me", headers=HEAD).json()["fixture"]
    page = ctx.new_page()
    page.set_default_timeout(11000)
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))

    def click(name):
        page.get_by_role("button", name=name).first.click()
        page.wait_for_timeout(680)

    def capture(name):
        page.mouse.move(4, 4)
        page.wait_for_timeout(600)
        page.screenshot(path="/tmp/v14-" + name + ".png")

    try:
        with page.expect_response(
            "**/api/v1/admin/finance*" if admin else API + "bookings", timeout=45000
        ):
            page.goto(BASE)
        page.wait_for_timeout(1400)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        if admin:
            with page.expect_response(API + "admin/zones") as res:
                click("Secteurs")
            assert res.value.ok
            field = page.get_by_role("textbox").first
            field.click()
            page.keyboard.type("Grand-Lahou")
            page.wait_for_timeout(700)
            with page.expect_response("**/api/v1/locations?q=*") as loc:
                click("Chercher le repère")
            assert loc.value.json()["items"][0]["name"] == "Grand-Lahou"
            capture("secteurs")
        else:
            click("Guide animé")
            capture("guide")
            click("Fermer")
            click("Me situer")
            with page.expect_response(API + "locations/reverse") as res:
                click("Accepter et me localiser")
            result = res.value.json()
            assert result["name"] == "Grand-Lahou" and result["distance_m"] < 100
            assert result["boundary"] == "Lahou-Kpanda" and result["boundary_uncertain"]
            capture("gps")
        assert not errors, errors
        print("OK", admin)
    except Exception:
        print(page.locator("body").aria_snapshot()[:1650])
        raise
    finally:
        ctx.request.post(API + "auth/logout", headers=HEAD, data={})
        ctx.close()


with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    check(browser, False)
    check(browser, True)
    browser.close()
