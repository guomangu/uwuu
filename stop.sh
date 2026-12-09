#!/usr/bin/env bash
set -Eeuo pipefail
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/containers/systemd"
units=(cloudmix-dev-api.service cloudmix-dev-web.service)
if [[ -d "$UNIT_DIR" ]]; then
  while IFS= read -r unit; do units+=("$unit"); done < <(find "$UNIT_DIR" -maxdepth 1 -type f -name 'cloudmix-*.container' -printf '%f\n' | sed 's/\.container$/.service/')
fi
systemctl --user disable --now "${units[@]}" 2>/dev/null || true
