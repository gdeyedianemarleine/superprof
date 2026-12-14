"""Recette sur les deux sessions locales. Ne pas modifier les horaires du pilote."""

import os
from datetime import datetime

from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3000"
HEADERS = {"X-Minprof": "1"}


def check(browser, teacher):
    role = "teacher" if teacher else "parent"
    context = browser.new_context(
        viewport={"width": 1280 if teacher else 390, "height": 920}
    )
    page = context.new_page()
    page.set_default_timeout(30000)
    writes = []

    def record(request):
        if request.method == "POST" and request.url.endswith(("/bookings", "/quotes")):
            writes.append(request.url)

    page.on("request", record)
    assert context.request.post(
        BASE + "/api/v1/auth/demo",
        headers=HEADERS,
        data={"account": int(teacher), "role": role},
    ).ok

    def button(name):
        return page.get_by_role("button", name=name).first

    try:
        with page.expect_response(
            "**/api/v1/bookings" if teacher else "**/api/v1/searches", timeout=60000
        ) as response:
            page.goto(BASE)
        assert response.value.ok
        page.wait_for_timeout(1400)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        if teacher:
            button("Dossier, offres et agenda").click()
            button("Modifier le dossier").wait_for()
            page.mouse.move(620, 550)
            page.mouse.wheel(0, 870)
            page.wait_for_timeout(850)
            button("Semaine et exceptions").click()
            page.get_by_text("Semaine type").first.wait_for()
            page.wait_for_timeout(900)
            page.screenshot(path="/tmp/agenda5.png")
        else:
            button("Voir le profil").click()
            with page.expect_response("**/api/v1/searches/*/slots?*") as slots:
                button("Voir les créneaux").click()
            assert slots.value.ok
            data = slots.value.json()
            assert data["slots"] and data["duration"] == 90
            instant = datetime.fromisoformat(data["slots"][0])
            choice = button(instant.strftime("%H h %M"))
            choice.scroll_into_view_if_needed()
            page.wait_for_timeout(900)
            page.screenshot(path="/tmp/slots5.png")
            with page.expect_response("**/api/v1/searches") as planned:
                choice.click()
            assert planned.value.ok
            assert any(
                item["id"] == data["offer"]
                and datetime.fromisoformat(item["start"].replace("Z", "+00:00"))
                == instant
                for item in planned.value.json()["items"]
            )
            button("Consulter le devis").wait_for()
            assert not writes
        print(role, "OK", flush=True)
    except Exception:
        print(page.locator("body").aria_snapshot()[-1400:])
        page.screenshot(path="/tmp/schedule-error-" + role + ".png")
        raise
    finally:
        context.request.post(BASE + "/api/v1/auth/logout", headers=HEADERS, data={})
        context.close()


with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    check(browser, False)
    check(browser, True)
    browser.close()
