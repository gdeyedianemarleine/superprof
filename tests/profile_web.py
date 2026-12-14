"""Lire un profil, ouvrir un dossier et prévisualiser une offre sans publication."""

import os
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3000"
HEADERS = {"X-Minprof": "1"}


def check(browser, teacher):
    role = "teacher" if teacher else "parent"
    context = browser.new_context(
        viewport={"width": 1280 if teacher else 390, "height": 960}
    )
    page = context.new_page()
    page.set_default_timeout(20000)
    changes = []

    def record(req):
        if req.method in ("POST", "PUT") and req.url.endswith(
            (
                "/me/offers",
                "/tutors/applications",
                "/me/application-draft",
                "/bookings",
                "/quotes",
            )
        ):
            changes.append(req.url)

    page.on("request", record)
    assert context.request.post(
        BASE + "/api/v1/auth/demo",
        headers=HEADERS,
        data={"account": int(teacher), "role": role},
    ).ok

    def button(name):
        return page.get_by_role("button", name=name).first

    def capture(name):
        page.wait_for_timeout(850)
        page.screenshot(path=f"/tmp/v6-{name}.png")

    try:
        with page.expect_response(
            "**/api/v1/bookings" if teacher else "**/api/v1/searches", timeout=60000
        ) as data:
            page.goto(BASE)
        assert data.value.ok
        page.wait_for_timeout(1200)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        if teacher:
            button("Dossier, offres et agenda").click()
            with page.expect_response("**/api/v1/me/application-draft") as draft:
                button("Modifier le dossier").click()
            assert draft.value.ok
            button("Enregistrer et continuer").wait_for()
            capture("draft")
            button("Fermer").click()
            page.wait_for_timeout(700)
            page.mouse.move(640, 600)
            page.mouse.wheel(0, 750)
            page.wait_for_timeout(750)
            button("Physique-chimie").click()
            with page.expect_response("**/api/v1/me/offers/preview") as preview:
                button("Prévisualiser").click()
            assert preview.value.ok and not preview.value.json()["published"]
            button("Confirmer l’offre").wait_for()
            capture("preview")
            button("Revenir").click()
            button("Prévisualiser").wait_for()
        else:
            with page.expect_response("**/api/v1/searches/*/profile?*") as response:
                button("Voir le profil").click()
            assert response.value.ok and len(response.value.json()["offers"]) >= 1
            button("Matières et tarifs").click()
            page.get_by_text("Votre sélection", exact=False).first.wait_for()
            capture("profile")
        assert not changes
        print(role, "OK", flush=True)
    except Exception:
        print(page.locator("body").aria_snapshot()[-1300:])
        capture("error-" + role)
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
