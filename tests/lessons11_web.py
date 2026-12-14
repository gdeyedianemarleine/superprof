"""Parcours parent avec offre de report d'un enseignant de test."""

from datetime import datetime, timedelta
import os
from uuid import uuid4
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3211"
API = BASE + "/api/v1/"
HEADERS = {"X-Minprof": "1"}


def session(browser, role, number):
    ctx = browser.new_context(viewport={"width": 390, "height": 1090})
    assert ctx.request.post(
        API + "auth/demo", headers=HEADERS, data=dict(role=role, account=number)
    ).ok
    return ctx


def check(browser):
    teacher = session(browser, "teacher", 1)
    parent = session(browser, "parent", 0)
    page = parent.new_page()
    page.set_default_timeout(7500)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))

    def click(label):
        print(label, flush=True)
        page.get_by_role("button", name=label, exact=True).first.click()
        page.wait_for_timeout(700)

    def capture(name):
        page.mouse.move(8, 8)
        page.wait_for_timeout(700)
        page.screenshot(path="/tmp/v11-" + name + ".png")

    try:
        bookings = teacher.request.get(API + "bookings", headers=HEADERS).json()
        source = next(x for x in bookings if x["state"] == "Confirmée")
        path = API + "bookings/" + source["id"] + "/reschedule"
        if not source["reschedule"]:
            stamp = datetime.fromisoformat(
                source["start"].replace("Z", "+00:00")
            ) + timedelta(hours=1)
            result = teacher.request.post(
                path,
                headers={**HEADERS, "Idempotency-Key": str(uuid4())},
                data=dict(
                    action="propose", start=stamp.isoformat(), version=source["version"]
                ),
            )
            assert result.ok, result.status
        with page.expect_response(API + "bookings", timeout=45000) as initial:
            page.goto(BASE)
        assert initial.value.ok
        page.wait_for_timeout(1250)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        page.get_by_role("tab", name="Séances").click()
        page.wait_for_timeout(850)
        click("Accepter le report")
        capture("report")
        with page.expect_response(path) as response:
            click("Confirmer")
        assert response.value.ok and not response.value.json()["reschedule"]
        with page.expect_response("**/weekly") as response:
            click("Répéter chaque semaine")
        assert response.value.ok and len(response.value.json()["items"]) == 4
        for i in [0, 2]:
            page.get_by_role("checkbox").nth(i).click()
            page.wait_for_timeout(300)
        capture("weekly")
        click("Vérifier la sélection")
        capture("review")
        click("Fermer")
        page.mouse.move(185, 655)
        page.mouse.wheel(0, 720)
        page.wait_for_timeout(650)
        with page.expect_response("**/assessment") as response:
            click("Progression scolaire")
        assert response.value.ok and response.value.json()["history"][-1]["delta"] == 4
        capture("scores")
        assert not errors, errors
        print("OK")
    except Exception:
        print(page.locator("body").aria_snapshot()[:1200])
        raise
    finally:
        for ctx in (teacher, parent):
            ctx.request.post(API + "auth/logout", headers=HEADERS, data={})
            ctx.close()


with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    check(browser)
    browser.close()
