"""Vérification isolée de la comparaison, des favoris, du JSON et de la couverture."""

import os
import json
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3210"
HEADERS = {"X-Minprof": "1"}


def check(browser, role, account, width):
    context = browser.new_context(viewport=dict(width=width, height=1050))
    page = context.new_page()
    page.set_default_timeout(9000)
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))
    assert context.request.post(
        BASE + "/api/v1/auth/demo",
        headers=HEADERS,
        data=dict(account=account, role=role),
    ).ok

    def click(name):
        print(name, flush=True)
        page.get_by_role("button", name=name).first.click()
        page.wait_for_timeout(580)

    def capture(name):
        page.mouse.move(5, 5)
        page.wait_for_timeout(750)
        page.screenshot(path="/tmp/v10-" + name + ".png")

    try:
        route = "admin/finance*" if role == "admin" else "searches"
        with page.expect_response("**/api/v1/" + route, timeout=45000) as initial:
            page.goto(BASE)
        assert initial.value.ok
        page.wait_for_timeout(1250)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        if role == "admin":
            with page.expect_response("**/admin/coverage*") as response:
                click("Couverture")
            assert response.value.ok and response.value.json()["totals"]["empty"] >= 17
            capture("coverage")
        else:
            assert len(initial.value.json()["items"]) >= 2
            click("Comparer")
            for i in range(2):
                page.get_by_role("checkbox").nth(i).click()
                page.wait_for_timeout(350)
            click("Comparer la sélection")
            page.get_by_role("button", name="Modifier la sélection").wait_for()
            capture("compare")
            click("Fermer")
            click("Voir le profil")
            with page.expect_response("**/me/favorites") as saved:
                click("Ajouter aux favoris")
            assert saved.value.ok and saved.value.json()["saved"]
            click("Fermer")
            click("Favoris")
            page.get_by_role("button", name="Retirer des favoris").first.wait_for()
            capture("favorites")
            with page.expect_response("**/me/favorites/*") as removal:
                click("Retirer des favoris")
            assert removal.value.ok and not removal.value.json()["saved"]
            click("Fermer")
            page.get_by_role("tab", name="Compte").click()
            page.wait_for_timeout(800)
            page.mouse.move(190, 675)
            page.mouse.wheel(0, 510)
            page.wait_for_timeout(650)
            click("Mes données")
            click("Accéder à mes données")
            with page.expect_response("**/me/privacy/challenge") as auth:
                click("Demander le code")
            page.get_by_role("textbox").last.click()
            page.keyboard.type(auth.value.json()["localCode"])
            click("Préparer mon export")
            with page.expect_download() as download:
                click("Télécharger le fichier JSON")
            data = json.loads(download.value.path().read_text())
            assert (
                data["schema"] == "minprof.personal.v1"
                and data["account"]["name"] == "Mariam K."
            )
            download.value.delete()
        assert not errors
        print(role, "OK", flush=True)
    finally:
        context.request.post(BASE + "/api/v1/auth/logout", headers=HEADERS, data={})
        context.close()


with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    check(browser, "parent", 0, 390)
    check(browser, "admin", 7, 1360)
    browser.close()
