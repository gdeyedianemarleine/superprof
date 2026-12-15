"""Vérifier la page publique sans s'authentifier, saisir de numéro ou envoyer de SMS."""

import json
import os
from pathlib import Path
import re
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3215"
RULES = json.loads((Path(__file__).resolve().parents[1] / "vercel.json").read_text())[
    "rewrites"
]


def destination(path):
    return next(
        rule["destination"] for rule in RULES if re.fullmatch(rule["source"], path)
    )


with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    for width, entry in [
        (360, "Trouver un répétiteur"),
        (390, "Trouver un répétiteur"),
        (1440, "Donner des cours"),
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
        page.route(
            BASE + "/api/v1/me", lambda route: route.fulfill(status=401, json={})
        )
        page.goto(BASE)
        page.locator("flt-semantics-placeholder").dispatch_event("click", timeout=30000)
        link = page.get_by_role("button", name=entry).first
        link.wait_for()
        page.wait_for_timeout(1000)
        screen = page.locator("body").aria_snapshot().lower()
        assert not any(word in screen for word in ("démo", "simulation", "fictif"))
        page.screenshot(path=f"/tmp/accueil-{width}.png")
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
        if width in (360, 1440):
            # Servir le fichier réellement ciblé par chaque réécriture Vercel.
            page.route(
                BASE + "/api/v1/public/subjects?*",
                lambda route: route.fulfill(
                    json={"items": [], "areas": [], "more": False, "page": 1}
                ),
            )
            for path in ("/contact", "/recherche-publique", "/admin/abonnements"):
                page.route(
                    BASE + path,
                    lambda route, request: route.fulfill(
                        response=route.fetch(
                            url=BASE + destination(request.url.removeprefix(BASE))
                        )
                    ),
                )
                page.goto(BASE + path)
                page.locator("flt-semantics-placeholder").dispatch_event(
                    "click", timeout=30000
                )
                if path == "/contact":
                    page.get_by_role("textbox").first.wait_for()
                    assert page.get_by_role("textbox").count() == 3
                elif path == "/recherche-publique":
                    page.get_by_text(
                        "Aucune offre publiée", exact=False
                    ).first.wait_for()
                    assert any("/public/subjects?page=1" in url for url in requests)
                else:
                    page.get_by_role(
                        "button", name="Trouver un répétiteur"
                    ).first.wait_for()
                assert not any("/api/v1/admin/" in u or "auth/" in u for u in requests)
                assert not errors, errors
        ctx.close()
    browser.close()
