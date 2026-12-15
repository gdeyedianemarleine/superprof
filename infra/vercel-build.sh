#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
node infra/vercel-output.mjs --check
# Use the same pinned SDK as GitHub Actions, in an ephemeral build directory.
export RUNNER_TEMP="$(mktemp -d)"
export GITHUB_PATH="$RUNNER_TEMP/path"
export FLUTTER_VERSION='3.35.7'
export FLUTTER_REVISION='adc901062556672b4138e18a4dc62a4be8f4b3c2'
export FLUTTER_SUPPRESS_ANALYTICS=true
bash infra/flutter-sdk.sh
export PATH="$RUNNER_TEMP/flutter/bin:$PATH"
(
    cd apps/flutter
    flutter pub get --enforce-lockfile
    flutter build web --release --no-pub --no-web-resources-cdn --no-wasm-dry-run --pwa-strategy=none
)
node infra/vercel-output.mjs
