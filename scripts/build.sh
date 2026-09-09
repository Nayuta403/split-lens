#!/bin/sh
set -eu
APP_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$APP_ROOT"
harmony build --modules entry --build-mode debug
exec /Users/nayuta/workspace/harm/dev/scripts/check-lint.sh "$APP_ROOT" entry/src/main/ets
