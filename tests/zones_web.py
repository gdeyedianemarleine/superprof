"""Sélection de secteur et lecture d’un dossier, sans décision ni réservation."""

import os
from playwright.sync_api import sync_playwright

BASE = "http://127.0.0.1:3000"
HEADERS = {"X-Minprof": "1"}


def check(browser, verifier):
    role = "verifier" if verifier else "parent"
    context = browser.new_context(
        viewport={"width": 1120 if verifier else 390, "height": 960}
    )
    page = context.new_page()
    page.set_default_timeout(15000)
    writes = []
    page.on(
        "request",
        lambda req: (
            writes.append(req.url)
            if req.method in ("POST", "PUT") and not req.url.endswith("/searches")
            else None
        ),
    )
    assert context.request.post(
        BASE + "/api/v1/auth/demo",
        headers=HEADERS,
        data={"account": 2 if verifier else 0, "role": role},
    ).ok

    def button(label):
        return page.get_by_role("button", name=label).first

    def capture(name):
        page.wait_for_timeout(700)
        page.screenshot(path="/tmp/v7-" + name + ".png")

    try:
        with page.expect_response(
            "**/api/v1/" + ("admin/applications" if verifier else "searches"),
            timeout=60000,
        ) as result:
            page.goto(BASE)
        assert result.value.ok
        page.wait_for_timeout(1000)
        page.locator("flt-semantics-placeholder").dispatch_event("click")
        if verifier:
            button("Examiner le dossier").click()
            page.get_by_text("Vérification du dossier", exact=False).first.wait_for()
            capture("verification")
        else:
            rows = result.value.json()
            zone = rows["zones"][0]
            assert (
                sum(1 for row in rows["items"] if row["zone"] == zone["id"])
                == zone["count"]
            )
            button("Choisir une zone").click()
            page.get_by_role("menuitemcheckbox", name=zone["label"]).first.click()
            button("Retirer la sélection").wait_for()
            capture("zone")
            button("Retirer la sélection").click()
            button("Retirer la sélection").wait_for(state="hidden")
        assert not writes, writes
        print(role, "OK", flush=True)
    except Exception:
        print(page.locator("body").aria_snapshot()[:1500])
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
