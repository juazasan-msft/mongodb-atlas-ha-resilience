#!/usr/bin/env sh
set -eu

if command -v azd >/dev/null 2>&1; then
  env_file="$(mktemp)"
  azd env get-values > "$env_file"
  # shellcheck disable=SC1090
  . "$env_file"
  rm -f "$env_file"
fi
