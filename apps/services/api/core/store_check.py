import hashlib, hmac, json, os, re, time
from http.client import HTTPSConnection
from django.http import Http404, JsonResponse
from .jeko import _uuid, JekoError


def check(request):
    if (request.method != "GET" or time.time() >= 1797350533
            or os.getenv("VERCEL_ENV") != "production"
            or request.META.get("HTTP_HOST") != "superprof-apps.vercel.app"
            or not hmac.compare_digest(hashlib.sha256(request.headers.get(
                "X-Minprof-Probe", "").encode()).hexdigest(), "03e205b6a2fc152ee417ef59c13b0e60d904dc9f08bb13c37ebfce1e15fe4b21")):
        raise Http404
    return JsonResponse({"state": inspect_store()}, headers={"Cache-Control": "no-store"})


def inspect_store():
    if os.getenv("JEKO_ENABLED") != "0":
        return "check_enabled"
    headers = {"Accept": "application/json"}
    for key in ("API_KEY", "API_KEY_ID"):
        value = os.getenv("JEKO_" + key, "")
        if not re.fullmatch(r"[!-~]{1,2048}", value):
            return "check_" + key
        headers["X-" + key.replace("_", "-")] = value
    raw_store = os.getenv("JEKO_STORE_ID", "")
    store = raw_store.strip().strip(chr(34) + chr(39)).lower()
    try:
        _uuid(store)
    except JekoError:
        store = None
    if not store:
        return "missing" if not raw_store else "invalid_format"
    if raw_store != store:
        return "cleanup_needed"
    conn = HTTPSConnection("api.jeko.africa", timeout=10)
    try:
        conn.request("GET", "/partner_api/stores", headers=headers)
        response = conn.getresponse()
        raw = response.read(1048577)
        if len(raw) > 1048576:
            return "size"
        if response.status != 200:
            if response.status == 503:
                if b"maintenance" in raw.lower():
                    return "http_503_maintenance"
                if b"cloudflare" in raw.lower():
                    return "http_503_cloudflare"
                if b"service unavailable" in raw.lower():
                    return "http_503_service_unavailable"
            if response.status == 403:
                for code in ("business_not_enabled_for_api_access", "partner_api_ip_not_whitelisted"):
                    if code.encode() in raw:
                        return code
            return "http_" + str(response.status)
        data = json.loads(raw)
        if isinstance(data, dict):
            data = data.get("stores", data.get("data", data.get("items")))
        if not isinstance(data, list):
            return "unexpected_format"
        if not store:
            return "authenticated_missing" if not raw_store else "authenticated_invalid_format"
        for item in data:
            if isinstance(item, dict) and item.get("id") == store:
                return "matched" if store == raw_store else "matched_after_cleanup"
        return "absent_from_response"
    except Exception:
        return "unavailable"
    finally:
        conn.close()
