#!/usr/bin/env bash
# Parse Telegram's production PEM with OpenSSL and independently verify
# the TL fingerprint in little-endian wire order. No private keys needed.
set -euo pipefail
key=$(openssl rsa -RSAPublicKey_in -in tests/fixtures/telegram-production.pem -noout -modulus -text)
[[ $key == *"Exponent: 65537 "* && $key =~ Modulus=([0-9A-F]{512})$ ]]
digest=$("${LUA:-lua}" /dev/stdin "${BASH_REMATCH[1]}" <<'LUA' | sha1sum
local n = arg[1]:gsub("..", function(pair) return string.char(tonumber(pair, 16)) end)
io.write("\xfe\0\1\0" .. n .. "\3\1\0\1")
LUA
)
[[ ${digest:24:16} == 85fd64de851d9dd0 ]]
echo "Telegram production fingerprint matches the published RSA public key"
