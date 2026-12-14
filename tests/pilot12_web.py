"""Recette Chromium sur minprof_ui12 avec des données exclusivement fictives."""

import os
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3212"
API = BASE + "/api/v1/"
HEAD = {"X-Minprof": "1"}
CONTENT = "Exercice de physique\nDécrire le changement d’état de la glace."
CSV = b"reference,amount,currency\n,5000,XOF\nMP-11111111111111111111111111111111,4500,XOF\n"


def login(browser, role, index, width=390):
    ctx = browser.new_context(viewport={"width": width, "height": 1030})
    assert ctx.request.post(
        API + "auth/demo", headers=HEAD, data=dict(role=role, account=index)
    ).ok
    return ctx


def check(ctx, admin):
    page = ctx.new_page()
    page.set_default_timeout(9500)
    errors = []
    page.on("pageerror", lambda e: errors.append(str(e)))

    def click(name):
        print(name, flush=True)
        page.get_by_role("button", name=name).first.click()
        page.wait_for_timeout(650)

    def capture(name):
        page.mouse.move(5, 8)
        page.wait_for_timeout(800)
        page.screenshot(path="/tmp/v12-" + name + ".png")

    try:
        with page.expect_response(
            API + ("admin/finance*" if admin else "searches"), timeout=45000
        ) as initial:
            page.goto(BASE)
        assert initial.value.ok
        page.wait_for_timeout(1200)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        if admin:
            click("Finances")
            click("Rapprocher un relevé")
            with page.expect_file_chooser() as pick:
                click("Choisir le fichier CSV")
            pick.value.set_files(
                {"name": "recette.csv", "mimeType": "text/csv", "buffer": CSV}
            )
            with page.expect_response(API + "admin/reconciliation") as result:
                click("Analyser le relevé")
            assert result.value.ok and len(result.value.json()["items"]) == 2
            capture("releve")
            with page.expect_download() as save:
                click("Exporter les écarts")
            assert "11111111" in save.value.path().read_text()
            save.value.delete()
        else:
            click("Créer une alerte")
            with page.expect_response(API + "me/waitlist") as result:
                click("Activer l’alerte")
            assert result.value.ok
            click("Mes alertes de disponibilité")
            capture("alerte")
            with page.expect_response(API + "me/waitlist/*") as removed:
                click("Désactiver l’alerte")
            assert removed.value.ok
            click("Fermer")
            page.get_by_role("tab", name="Séances").click()
            page.wait_for_timeout(700)
            click("Fiches pédagogiques")
            click("Lire la fiche")
            capture("fiche")
            with page.expect_download() as save:
                click("Télécharger le fichier TXT")
            assert save.value.path().read_text(encoding="utf-8-sig") == CONTENT
            save.value.delete()
        assert not errors, errors
        print("OK", flush=True)
    except Exception:
        print(page.locator("body").aria_snapshot()[:900])
        raise


with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    teacher = login(browser, "teacher", 1)
    admin = login(browser, "admin", 7, 1360)
    parent = login(browser, "parent", 0)
    try:
        bookings = teacher.request.get(API + "bookings", headers=HEAD).json()
        lesson = next(b for b in bookings if b["state"] == "Confirmée")
        assert teacher.request.post(
            API + "materials/" + lesson["id"],
            headers=HEAD,
            data=dict(title="La fusion", text=CONTENT),
        ).ok
        check(parent, False)
        check(admin, True)
    finally:
        for ctx in [teacher, parent, admin]:
            ctx.request.post(API + "auth/logout", headers=HEAD, data={})
            ctx.close()
        browser.close()
