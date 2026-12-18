#!/usr/bin/env bash
set -euo pipefail

SCRIPTS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPTS_DIR/lib/env.sh"

FROM=""
if [ "${1:-}" = "--from" ]; then
	FROM="$2"
	shift 2
fi

LOG_DIR="$BUILD_ROOT/logs-$ARCH"
mkdir -p "$LOG_DIR"
for port in $($PY "$SCRIPTS_DIR/py/build-order.py" "$PORTS_DIR" "$@"); do
	if [ -n "$FROM" ]; then
		[ "$port" = "$FROM" ] || continue
		FROM=""
	fi
	log="$LOG_DIR/${port//\//_}.log"
	if "$SCRIPTS_DIR/build-pkg.sh" "$port" > "$log" 2>&1; then
		echo "ok   $port"
	else
		echo "FAIL $port ($log)"
		exit 1
	fi
done
