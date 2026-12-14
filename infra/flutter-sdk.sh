#!/usr/bin/env bash
# Installation isolée du SDK dans le répertoire temporaire du job GitHub.
set -euo pipefail
sdk="${RUNNER_TEMP:?}/flutter"
git clone --depth 1 --branch "${FLUTTER_VERSION:?}" https://github.com/flutter/flutter.git "$sdk"
if [[ "$(git -C "$sdk" rev-parse HEAD)" != "${FLUTTER_REVISION:?}" ]]; then
    echo "Révision Flutter différente de la révision attendue." >&2
    exit 1
fi
echo "$sdk/bin" >> "${GITHUB_PATH:?}"
"$sdk/bin/flutter" --version
