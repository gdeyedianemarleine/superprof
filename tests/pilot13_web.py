"""Contrôle Chromium sans paiement, limité à la base de recette de Bouaké."""

import os
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3213"
API = BASE + "/api/v1/"
HEAD = {"X-Minprof": "1"}


def check(browser, teacher):
    ctx = browser.new_context(viewport={"width": 390, "height": 1040})
    assert ctx.request.post(
        API + "auth/demo",
        headers=HEAD,
        data=dict(role="teacher" if teacher else "parent", account=int(teacher)),
    ).ok
    me = ctx.request.get(API + "me", headers=HEAD).json()
    assert me["city"] == "Bouaké" and me["fixture"]
    page = ctx.new_page()
    page.set_default_timeout(8500)
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))

    def click(label, role="button"):
        print(label, flush=True)
        page.get_by_role(role, name=label).first.click()
        page.wait_for_timeout(650)

    def capture(name):
        page.mouse.move(5, 4)
        page.wait_for_timeout(800)
        page.screenshot(path="/tmp/v13-" + name + ".png")

    try:
        with page.expect_response(API + "bookings", timeout=45000):
            page.goto(BASE)
        page.wait_for_timeout(1250)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        await_route = "me/earnings" if teacher else "me/packages"
        click("Bilan", "tab")
        with page.expect_response(API + await_route) as initial:
            click("Reversements Jèko" if teacher else "Forfaits de suivi")
        assert initial.value.ok
        if teacher:
            assert initial.value.json()["gross"] == 0
            capture("earnings")
        else:
            if not initial.value.json()["items"]:
                click("Nouveau forfait")
                click("Matière")
                page.wait_for_timeout(550)
                page.get_by_role("menuitem", name="Mathématiques").last.click()
                page.wait_for_timeout(550)
                click("Vérifier le forfait")
                with page.expect_response(API + "me/packages") as saved:
                    click("Créer le forfait")
                assert saved.value.ok and saved.value.json()["remaining"] == 4
            capture("package")
            click("Fermer")
            click("Compte", "tab")
            click("English")
            page.wait_for_timeout(650)
            capture("english")
            click("Lessons", "tab")
            assert (
                ctx.request.get(API + "me", headers=HEAD).json()["session_id"]
                == me["session_id"]
            )
            assert (
                ctx.request.get(API + "me/packages", headers=HEAD).json()["items"][0][
                    "remaining"
                ]
                == 4
            )
        assert not errors, errors
        print("OK", flush=True)
    except Exception:
        print(page.locator("body").aria_snapshot()[:1100])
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
