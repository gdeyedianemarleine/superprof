"""Vérifier la page publique sans s'authentifier, saisir de numéro ou envoyer de SMS."""

import os
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3215"
with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    for width, entry in [
        (390, "Trouver un répétiteur"),
        (1280, "Donner des cours"),
        (768, "Espace du personnel"),
    ]:
        ctx = browser.new_context(viewport=dict(width=width, height=915))
        page = ctx.new_page()
        page.set_default_timeout(12000)
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))
        requests = []
        page.on(
            "request",
            lambda req: requests.append(req.url) if "/api/v1/" in req.url else None,
        )
        # Static local export has no API. Reproduce Django's anonymous response
        # to /me without creating a user or intercepting any SMS request.
        page.route(BASE + "/api/v1/me", lambda route: route.fulfill(status=401, json={}))
        page.goto(BASE)
        page.locator("flt-semantics-placeholder").dispatch_event("click", timeout=30000)
        link = page.get_by_role("button", name=entry).first
        link.wait_for()
        page.wait_for_timeout(500)
        screen = page.locator("body").aria_snapshot().lower()
        assert not any(word in screen for word in ("démo", "simulation", "fictif"))
        if width == 390:
            page.screenshot(path="/tmp/v15-accueil.png")
        link.click()
        page.mouse.move(2, 2)
        page.wait_for_timeout(650)
        screen = page.locator("body").aria_snapshot()
        print(width, screen[-300:])
        if width == 768:
            assert "Vérification" in screen and "Administration" in screen
        else:
            assert "Demander un code" in screen
            assert page.get_by_role("textbox").first.input_value() == ""
            if width == 1280:
                page.screenshot(path="/tmp/v15-acces.png")
        assert not any("auth/" in url for url in requests)
        assert not errors, errors
        ctx.close()
    browser.close()
