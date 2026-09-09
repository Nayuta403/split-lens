#!/bin/sh
set -eu
APP_ROOT=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$APP_ROOT"
if [ "${1:-}" = "--help" ]; then
  printf '%s\n' 'Usage: scripts/run.sh DEVICE_NAME_OR_SERIAL' 'Build, install and launch SplitLens on the explicitly selected device.'
  exit 0
fi
if [ "$#" -ne 1 ]; then
  printf '%s\n' 'Please supply a device name or serial from: harmony device list --format json' >&2
  exit 2
fi
exec harmony run --module entry --device "$1" --build-mode debug
