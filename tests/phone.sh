#!/usr/bin/env bash
# Exercise the exact enabled package. Build separate from the plain test suite.
set -euo pipefail
cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.."
export PAPERGRAM_PHONE_URL=https://papergram.example.org
export PAPERGRAM_RELAY_URL=https://pair.example.org
bash tools/bundle --test
export LUA_PATH='dist/test/?.lua;;'
node tests/phone-interop.mjs
