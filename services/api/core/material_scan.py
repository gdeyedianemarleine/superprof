"""Analyse des fiches binaires. Aucun chemin local ni URL fourni par le client."""

import base64
import binascii
import ipaddress
import json
import os
from pathlib import Path
import socket
import struct
import subprocess
import sys
from time import monotonic

from .common import Failure, require
from .public_text import has_contact, WARNING

MAX_BINARY_BYTES = 1024 * 1024
FORMATS = {"pdf": b"%PDF-", "png": b"\x89PNG\r\n\x1a\n", "jpg": b"\xff\xd8\xff"}
PRIVATE = tuple(
    ipaddress.ip_network(cidr)
    for cidr in ("127.0.0.0/8", "10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
)
UNAVAILABLE = "Analyse antivirus indisponible. Réessayez ultérieurement."
REJECTED = "Document refusé. Choisissez un PDF simple ou une image JPEG ou PNG valide."


def configuration():
    host = os.getenv("MINPROF_CLAMAV_HOST", "").strip()
    port = os.getenv("MINPROF_CLAMAV_PORT", "3310")
    if (
        not host
        or not port.isascii()
        or not port.isdigit()
        or len(port) > 5
        or not 1 <= int(port) <= 65535
    ):
        return None
    try:
        address = ipaddress.ip_address(host)
    except ValueError:
        pass  # Les noms du réseau interne sont résolus uniquement lors du dépôt.
    else:
        if not any(address in network for network in PRIVATE):
            return None
    return host, int(port)


def scan(blob):
    config = configuration()
    require(config, UNAVAILABLE, 503)
    host, port = config
    try:
        # Utiliser l'adresse numérique vérifiée, sans seconde résolution DNS.
        ips = {
            row[4][0] for row in socket.getaddrinfo(host, port, type=socket.SOCK_STREAM)
        }
        require(
            ips
            and all(
                any(ipaddress.ip_address(ip) in net for net in PRIVATE) for ip in ips
            ),
            UNAVAILABLE,
            503,
        )
        deadline = monotonic() + 3
        with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as conn:
            conn.settimeout(3)
            conn.connect((sorted(ips)[0], port))
            segments = [b"zINSTREAM\0"]
            for offset in range(0, len(blob), 65536):
                chunk = blob[offset : offset + 65536]
                segments.extend((struct.pack("!I", len(chunk)), chunk))
            segments.append(struct.pack("!I", 0))
            conn.settimeout(max(0.001, deadline - monotonic()))
            conn.sendall(b"".join(segments))
            reply = b""
            while b"\0" not in reply and len(reply) < 1024:
                require(monotonic() < deadline, UNAVAILABLE, 503)
                conn.settimeout(max(0.001, deadline - monotonic()))
                part = conn.recv(1024 - len(reply))
                if not part:
                    break
                reply += part
    except (OSError, ValueError, OverflowError):
        raise Failure(UNAVAILABLE, 503) from None
    if reply.endswith(b" FOUND\0"):
        raise Failure("Document refusé par l’analyse antivirus.", 422)
    require(reply == b"stream: OK\0", UNAVAILABLE, 503)


def process(kind, encoded):
    require(isinstance(kind, str) and kind in FORMATS, REJECTED)
    require(
        isinstance(encoded, str)
        and 0 < len(encoded) <= 4 * ((MAX_BINARY_BYTES + 2) // 3),
        "Fichier de 1 Mio maximum.",
    )
    try:
        blob = base64.b64decode(encoded, validate=True)
    except (binascii.Error, ValueError):
        raise Failure(REJECTED, 422) from None
    require(len(blob) <= MAX_BINARY_BYTES and blob.startswith(FORMATS[kind]), REJECTED)
    output, safe = inspect_binary(blob, kind)
    require(not has_contact(output["text"]), WARNING)
    return dict(format=kind, base64=output["base64"]), len(safe)


def inspect_binary(blob, kind):
    """Analyse commune aux documents privés et fiches pédagogiques."""
    scan(blob)
    # Limiter les effets d'un fichier très compressé et ne jamais interpréter
    # ses structures dans le processus HTTP. Le lecteur ne reçoit aucun secret.
    try:
        parsed = subprocess.run(
            [
                sys.executable,
                "-I",
                str(Path(__file__).with_name("material_reader.py")),
                kind,
            ],
            input=blob,
            stdout=subprocess.PIPE,
            stderr=subprocess.DEVNULL,
            timeout=3,
            env={},
            check=False,
        )
    except (OSError, subprocess.TimeoutExpired):
        raise Failure("Contrôle du format indisponible.", 503) from None
    require(parsed.returncode != 3, "Contrôle du format indisponible.", 503)
    require(parsed.returncode == 0, REJECTED)
    output = json.loads(parsed.stdout)
    safe = base64.b64decode(output["base64"], validate=True)
    limit = 2_000_000 if kind == "identity" else MAX_BINARY_BYTES
    signature = FORMATS["pdf" if kind == "identity" else kind]
    require(0 < len(safe) <= limit and safe.startswith(signature), REJECTED)
    if safe != blob:
        scan(safe)
    return output, safe
