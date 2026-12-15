import sys

try:
    from vercel_wsgi import app
except Exception as error:
    # Aucun détail d'exception, chemin, hôte ou paramètre dans la réponse.
    import json

    print("Django startup failure:", type(error).__name__, file=sys.stderr)
    reason = "startup"
    if isinstance(error, ModuleNotFoundError):
        reason = (
            error.name
            if error.name in {"django", "fiona", "vercel_wsgi", "core"}
            else "dependency"
        )
    elif isinstance(error, (ImportError, OSError, StopIteration)):
        reason = type(error).__name__
        for lib in (
            "libexpat",
            "libstdc++",
            "libgdal",
            "libproj",
            "libgeos",
            "libsqlite",
            "libcrypto",
            "libcurl",
            "libssl",
            "libgcc",
            "libz",
            "proj.db",
            "civ_places",
            "fiona",
            "GLIBC",
        ):
            if lib in str(error):
                reason = lib
                break
    elif isinstance(error, RuntimeError):
        reason = "initialization"
    else:
        reason = "configuration"
    if reason in {"libexpat", "initialization", "OSError"}:
        import platform

        reason += "-" + platform.machine()
    failure = json.dumps(
        {"service": "MINPROF", "status": "unavailable", "component": reason}
    ).encode()

    def app(environ, start_response):
        start_response(
            "503 Service Unavailable",
            [("Content-Type", "application/json"), ("Cache-Control", "no-store")],
        )
        return [failure]
