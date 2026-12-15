#!/usr/bin/env bash
# Compatibilité avec les projets Vercel dont la commande a été saisie à la main.
set -euo pipefail
cd "$(dirname "$0")/.."
exec node build-web.mjs
