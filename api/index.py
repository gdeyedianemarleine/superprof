import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "apps/services/api"))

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
        reason = "native"
    elif isinstance(error, RuntimeError):
        reason = "initialization"
    else:
        reason = "configuration"
    failure = json.dumps(
        {"service": "MINPROF", "status": "unavailable", "component": reason}
    ).encode()

    def app(environ, start_response):
        start_response(
            "503 Service Unavailable",
            [("Content-Type", "application/json"), ("Cache-Control", "no-store")],
        )
        return [failure]
