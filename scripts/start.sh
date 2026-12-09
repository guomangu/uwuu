#!/usr/bin/env bash
set -Eeuo pipefail
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
if [[ -f "$SCRIPT_DIR/hoodik/Cargo.toml" ]]; then ROOT="$SCRIPT_DIR"; else ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"; fi
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/containers/systemd"
loginctl enable-linger "$(id -un)" 2>/dev/null || true
unit_user_dir="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"
mkdir -p "$unit_user_dir"

if [[ -d "$UNIT_DIR" ]] && compgen -G "$UNIT_DIR/cloudmix-*.container" >/dev/null; then
  mapfile -t units < <(find "$UNIT_DIR" -maxdepth 1 -type f -name 'cloudmix-*.container' -printf '%f\n' | sed 's/\.container$/.service/')
else
  # Local development mode: expose the Hoodik dev API and PWA only on loopback.
  cat > "$unit_user_dir/cloudmix-dev-api.service" <<UNIT
[Unit]
Description=Cloudmix local Hoodik development API
After=network.target
StartLimitIntervalSec=0

[Service]
Type=simple
WorkingDirectory=$ROOT/hoodik
Environment=PATH=$HOME/.cargo/bin:$HOME/.local/bin:/usr/bin:/bin
Environment=DATA_DIR=$HOME/.local/share/cloudmix-dev/data
Environment=HTTP_ADDRESS=127.0.0.1
Environment=HTTP_PORT=5443
Environment=APP_URL=http://127.0.0.1:5443
Environment=APP_CLIENT_URL=http://localhost:5173
Environment=OPENSSL_NO_VENDOR=1
Environment=SSL_DISABLED=true
ExecStart=$HOME/.cargo/bin/cargo run --bin hoodik
Restart=always
RestartSec=5s

[Install]
WantedBy=default.target
UNIT
  cat > "$unit_user_dir/cloudmix-dev-web.service" <<UNIT
[Unit]
Description=Cloudmix local Hoodik web development server
After=network.target cloudmix-dev-api.service
StartLimitIntervalSec=0

[Service]
Type=simple
WorkingDirectory=$ROOT/hoodik
Environment=PATH=$HOME/.cargo/bin:$HOME/.local/bin:/usr/bin:/bin
ExecStart=$HOME/.local/bin/yarn workspace @hoodik/web run dev --host 127.0.0.1
Restart=always
RestartSec=5s

[Install]
WantedBy=default.target
UNIT
  units=(cloudmix-dev-api.service cloudmix-dev-web.service)
fi

for unit in "${units[@]}"; do
  dropin="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user/${unit}.d"
  mkdir -p "$dropin"
  cat > "$dropin/always-restart.conf" <<'UNIT'
[Unit]
StartLimitIntervalSec=0

[Service]
Restart=always
RestartSec=5s
UNIT
done
systemctl --user daemon-reload
systemctl --user enable --now "${units[@]}"
systemctl --user --no-pager --full status "${units[@]}"
