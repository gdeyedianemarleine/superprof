import json
import os
from pathlib import Path
from playwright.sync_api import sync_playwright
from urllib.parse import urlparse

base = os.getenv("MINPROF_TEST_ORIGIN", "http://127.0.0.1:3000")
root = Path("/tmp/integration")


def route(r):
    p = root / (urlparse(r.request.url).path.lstrip("/") or "index.html")
    if p.is_file() and root in p.resolve().parents:
        r.fulfill(path=p)
    else:
        r.continue_()


with sync_playwright() as engine:
    browser = engine.chromium.launch(
        executable_path=os.getenv("CHROME", "/usr/bin/chromium"),
        args=["--no-sandbox", "--enable-unsafe-swiftshader"],
    )
    page = browser.new_page(viewport={"width": 1440, "height": 940})
    page.route(base + "/main.dart.js*", route)

    def console(event):
        print(event.text[:300], flush=True)
        if event.text == "MINPROF_INPUT_READY":
            page.keyboard.type("Distinguer masse et poids", delay=35)

    page.on("console", console)
    page.on("pageerror", lambda e: print(str(e)[:300]))
    page.on(
        "response",
        lambda r: print(r.status, urlparse(r.url).path) if "/api/" in r.url else None,
    )
    page.goto(base)
    page.wait_for_function("typeof window.$flutterDriver === 'function'")
    page.evaluate("window.$flutterDriver(JSON.stringify({command:'request_data'}))")
    page.wait_for_function("window.$flutterDriverResult != null", timeout=90000)
    page.screenshot(path="/tmp/minprof-flow.png")
    result = json.loads(page.evaluate("window.$flutterDriverResult"))
    print(str(result)[:700])
    assert (
        not result["isError"]
        and json.loads(result["response"]["message"])["result"] == "true"
    )
    browser.close()
