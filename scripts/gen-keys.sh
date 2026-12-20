#!/usr/bin/env bash
# Generate Harmonia OS release signing keys (AVB RSA-4096 + OTA/archive RSA-4096).
# Keys are stored under .build/keys/release/ (gitignored) and NEVER committed.
set -euo pipefail
SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

REL_KEYS="$KEYS_DIR/release"
mkdir -p "$REL_KEYS"
chmod 700 "$REL_KEYS"

gen_rsa4096() {
	local out="$1"
	if [ -f "$out" ]; then
		echo ">>> keeping existing $out"
		return
	fi
	echo ">>> generating $out"
	openssl genrsa -out "$out" 4096 2>/dev/null
	chmod 600 "$out"
}

gen_rsa4096 "$REL_KEYS/avb_rsa4096.pem"
gen_rsa4096 "$REL_KEYS/avb_system_rsa4096.pem"
gen_rsa4096 "$REL_KEYS/releasekey.pem"

if [ ! -f "$REL_KEYS/releasekey.x509.pem" ]; then
	echo ">>> generating $REL_KEYS/releasekey.x509.pem"
	openssl req -new -x509 -sha256 -key "$REL_KEYS/releasekey.pem" \
		-out "$REL_KEYS/releasekey.x509.pem" -days 3650 \
		-subj "/CN=Harmonia OS Release/O=Harmonia OS"
fi

if [ ! -f "$REL_KEYS/releasekey.pk8" ]; then
	echo ">>> generating $REL_KEYS/releasekey.pk8"
	openssl pkcs8 -in "$REL_KEYS/releasekey.pem" -topk8 -outform DER \
		-out "$REL_KEYS/releasekey.pk8" -nocrypt
	chmod 600 "$REL_KEYS/releasekey.pk8"
fi

if [ ! -f "$REL_KEYS/avb_rsa4096.avbpubkey" ]; then
	"$HOST_BIN/avbtool" extract_public_key \
		--key "$REL_KEYS/avb_rsa4096.pem" \
		--output "$REL_KEYS/avb_rsa4096.avbpubkey"
fi

echo ">>> Harmonia release keys ready in $REL_KEYS:"
ls -la "$REL_KEYS"
