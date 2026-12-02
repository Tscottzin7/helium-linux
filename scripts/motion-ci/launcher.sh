#!/usr/bin/env bash
set -euo pipefail
runtime=$(cd -- "$(dirname -- "$(readlink -f -- "${BASH_SOURCE[0]}")")" && pwd)
if [[ $# == 1 && $1 == --version ]]; then
  exec "$runtime/helium-wrapper" --version
fi
mode=${1:-balanced}
if (( $# > 1 )) || [[ ! "$mode" =~ ^(off|balanced|expressive)$ ]]; then
  printf 'Uso: %s [off|balanced|expressive]\n' "$0" >&2
  exit 2
fi
profile="${XDG_DATA_HOME:-$HOME/.local/share}/helium-motion-v1-profiles/$mode"
mkdir -p -m 700 "$profile"
exec "$runtime/helium-wrapper" --ozone-platform=wayland --helium-motion-pack="$mode" \
  --user-data-dir="$profile" --class=helium-motion-v1 --password-store=basic \
  --no-first-run --no-default-browser-check about:blank
