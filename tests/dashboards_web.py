"""Recette sur la base isolée de dashboard_data.py uniquement."""

import os
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3199"
HEADERS = {"X-Minprof": "1"}


def check(browser, role, account, width):
    context = browser.new_context(viewport={"width": width, "height": 980})
    page = context.new_page()
    page.set_default_timeout(8000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    assert context.request.post(
        BASE + "/api/v1/auth/demo",
        headers=HEADERS,
        data={"account": account, "role": role},
    ).ok

    def click(label):
        page.get_by_role(
            "tab" if width == 390 and label in ("Bilan", "Séances") else "button",
            name=label,
        ).first.click()

    def capture(label):
        page.wait_for_timeout(800)
        page.screenshot(path="/tmp/v9-" + label + ".png")

    try:
        route = "admin/finance*" if role == "admin" else "bookings"
        with page.expect_response("**/api/v1/" + route, timeout=45000) as initial:
            page.goto(BASE)
        assert initial.value.ok
        page.wait_for_timeout(1200)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        if role == "admin":
            data = initial.value.json()
            assert data["fixture"] and data["overview"]["completed"] == 3
            totals = data["totals"]
            assert [totals[k]["amount"] for k in ("due", "confirmed", "declared")] == [
                5000,
                5000,
                5750,
            ], totals
            capture("admin")
            for label, endpoint in [
                ("Finances", "finance"),
                ("Utilisateurs", "accounts"),
            ]:
                with page.expect_response(
                    "**/api/v1/admin/" + endpoint + "*"
                ) as response:
                    click(label)
                assert response.value.ok
                items = response.value.json()["items"]
                assert items and all(
                    not {"phone", "name", "email"} & row.keys() for row in items
                )
                capture(endpoint)
        else:
            click("Bilan")
            page.get_by_role("group", name="Tableau de bord").first.wait_for()
            capture(role)
            if role == "parent":
                click("Séances")
                page.wait_for_timeout(700)
                with page.expect_response("**/bookings/*/contact") as response:
                    click("Afficher le nom")
                assert (
                    response.value.ok
                    and "no-store" in response.value.headers["cache-control"]
                )
                assert set(response.value.json()) == {"name", "phone"}
                click("Fermer les coordonnées")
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
    for params in [("parent", 0, 390), ("teacher", 1, 1350), ("admin", 7, 1360)]:
        check(browser, *params)
    browser.close()
