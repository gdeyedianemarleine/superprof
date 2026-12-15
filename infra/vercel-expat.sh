#!/usr/bin/env bash
# Cible Linux x86_64. Exécuter depuis la racine avec GCC, CMake et glibc.
set -euo pipefail
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
curl -fsSL https://deb.debian.org/debian/pool/main/e/expat/expat_2.9.0.orig.tar.gz -o "$work/source.tar.gz"
echo "6e8ce7b52ebbaa423c59becc7cf1e6875c42e49228c062ac8123c10e700cec27  $work/source.tar.gz" | sha256sum -c -
tar -xzf "$work/source.tar.gz" -C "$work"
src="$work/libexpat-R_2_9_0/expat"
# Amazon Linux 2023 inclut getrandom, mais pas arc4random de glibc 2.36.
cmake -S "$src" -B "$work/build" -DHAVE_ARC4RANDOM=OFF -DHAVE_ARC4RANDOM_BUF=OFF \
  -DEXPAT_BUILD_TOOLS=OFF -DEXPAT_BUILD_EXAMPLES=OFF -DEXPAT_BUILD_TESTS=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build "$work/build" -j4
cp "$src/COPYING" apps/services/api/native/
cp -L "$work/build/libexpat.so.1" apps/services/api/native/expat-x86_64.so
# ziglang 0.13.0 fournit le compilateur croisé.
cat > "$work/armcc" <<'COMPILER'
#!/bin/sh
exec zig cc -target aarch64-linux-gnu.2.28 "$@"
COMPILER
chmod +x "$work/armcc"
CC="$work/armcc" cmake -S "$src" -B "$work/arm" -DCMAKE_SYSTEM_NAME=Linux -DCMAKE_SYSTEM_PROCESSOR=aarch64 \
  -DHAVE_ARC4RANDOM=OFF -DHAVE_ARC4RANDOM_BUF=OFF -DEXPAT_BUILD_TOOLS=OFF \
  -DEXPAT_BUILD_EXAMPLES=OFF -DEXPAT_BUILD_TESTS=OFF -DCMAKE_BUILD_TYPE=Release
cmake --build "$work/arm" -j4
cp -L "$work/arm/libexpat.so.1" apps/services/api/native/expat-aarch64.so
