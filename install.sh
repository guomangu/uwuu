#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
cd "$ROOT"
export PATH="$HOME/.cargo/bin:$PATH"

die() { printf 'Erreur: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

printf 'Initialisation Cloudmix dans %s\n' "$ROOT"

for tool in git curl podman; do have "$tool" || die "outil requis absent: $tool"; done

if ! have rustup; then
  rustup_script="$(mktemp)"
  curl -fsSL https://sh.rustup.rs -o "$rustup_script"
  sh "$rustup_script" -y --profile minimal --default-toolchain stable --no-modify-path
  python3 -c 'import os,sys; os.unlink(sys.argv[1])' "$rustup_script"
fi
export PATH="$HOME/.cargo/bin:$PATH"
rustup target add wasm32-unknown-unknown aarch64-linux-android armv7-linux-androideabi x86_64-linux-android

# Hoodik client requires this exact sibling checkout; never silently float it.
expected="$(tr -d '[:space:]' < hoodik-client/HOODIK_REF)"
actual="$(git -C hoodik rev-parse HEAD)"
if [[ "$actual" != "$expected" ]]; then
  git -C hoodik fetch origin "$expected"
  git -C hoodik checkout --detach "$expected"
fi

rustc --version
cargo --version

if ! have just; then cargo install just --locked; fi
if ! have wasm-pack; then cargo install wasm-pack --locked; fi
mkdir -p "$HOME/.local/bin"
ln -sfn "$HOME/.cargo/bin/just" "$HOME/.local/bin/just"
ln -sfn "$HOME/.cargo/bin/wasm-pack" "$HOME/.local/bin/wasm-pack"

if ! have flutter; then
  mkdir -p "$ROOT/.tools"
  git clone --depth 1 --branch stable https://github.com/flutter/flutter.git "$ROOT/.tools/flutter"
  export PATH="$ROOT/.tools/flutter/bin:$PATH"
  mkdir -p "$HOME/.local/bin"
  ln -sfn "$ROOT/.tools/flutter/bin/flutter" "$HOME/.local/bin/flutter"
  ln -sfn "$ROOT/.tools/flutter/bin/dart" "$HOME/.local/bin/dart"
  printf 'Flutter installé dans %s/.tools/flutter (liens dans ~/.local/bin).\n' "$ROOT"
else
  FLUTTER_VERSION="$(flutter --version | head -1)"
  printf 'Flutter détecté: %s\n' "$FLUTTER_VERSION"
fi

SDK="$HOME/Android/Sdk"
export ANDROID_HOME="$SDK" ANDROID_SDK_ROOT="$SDK"
export ANDROID_NDK_HOME="$SDK/ndk/28.2.13676358"
export PATH="$SDK/cmdline-tools/latest/bin:$SDK/platform-tools:$PATH"
if [[ ! -x "$SDK/cmdline-tools/latest/bin/android" ]]; then
  mkdir -p "$SDK/cmdline-tools/latest"
  sdk_tmp="$(mktemp -d)"
  curl -fL https://dl.google.com/android/repository/commandlinetools-linux-15859902_latest.zip -o "$sdk_tmp/android-tools.zip"
  sdk_hash="$(sha256sum "$sdk_tmp/android-tools.zip" | cut -d' ' -f1)"
  [[ "$sdk_hash" == "4e4c464f145a7512b57d088ac6c278c03c9eea610886b35a5e0804e74eedf583" ]] || die 'SHA-256 Android command-line tools invalide'
  unzip -q "$sdk_tmp/android-tools.zip" -d "$sdk_tmp/extract"
  cp -a "$sdk_tmp/extract/cmdline-tools/." "$SDK/cmdline-tools/latest/"
  python3 -c 'import shutil,sys; shutil.rmtree(sys.argv[1])' "$sdk_tmp"
fi
"$SDK/cmdline-tools/latest/bin/android" --no-metrics sdk install platforms/android-36 build-tools/36.0.0 ndk/28.2.13676358 platform-tools

JDK17="$(find "$HOME/.local/opt" -maxdepth 1 -type d -name 'jdk-17*' -print -quit 2>/dev/null || true)"
if [[ -z "$JDK17" ]]; then
  jdk_meta="$(mktemp)"
  curl -fsSL 'https://api.adoptium.net/v3/assets/latest/17/hotspot?architecture=x64&image_type=jdk&os=linux' -o "$jdk_meta"
  jdk_info="$(python3 -c 'import json,sys; p=json.load(open(sys.argv[1]))[0]["binary"]["package"]; print("\t".join((p["link"],p["checksum"],p["name"])))' "$jdk_meta")"
  IFS=$'\t' read -r jdk_url jdk_sha jdk_file <<< "$jdk_info"
  mkdir -p "$HOME/.local/opt"
  curl -fL "$jdk_url" -o "$HOME/.local/opt/$jdk_file"
  [[ "$(sha256sum "$HOME/.local/opt/$jdk_file" | cut -d' ' -f1)" == "$jdk_sha" ]] || die 'SHA-256 JDK 17 invalide'
  tar -xzf "$HOME/.local/opt/$jdk_file" -C "$HOME/.local/opt"
  JDK17="$(find "$HOME/.local/opt" -maxdepth 1 -type d -name 'jdk-17*' -print -quit)"
  python3 -c 'import os,sys; os.unlink(sys.argv[1])' "$jdk_meta"
  python3 -c 'import os,sys; os.unlink(sys.argv[1])' "$HOME/.local/opt/$jdk_file"
fi
export JAVA_HOME="$JDK17"
export PATH="$JAVA_HOME/bin:$PATH"

cat > "$ROOT/env.sh" <<EOF
# Charger avec: source ./env.sh
export ANDROID_HOME="$SDK"
export ANDROID_SDK_ROOT="$SDK"
export ANDROID_NDK_HOME="$SDK/ndk/28.2.13676358"
export JAVA_HOME="$JDK17"
export PATH="$JAVA_HOME/bin:$SDK/cmdline-tools/latest/bin:$SDK/platform-tools:$ROOT/.tools/flutter/bin:$HOME/.cargo/bin:\$PATH"
EOF

if ! have yarn; then npm install --global --prefix "$HOME/.local" yarn@1.22.19; fi
if ! have bacon; then cargo install bacon --locked; fi
export PATH="$HOME/.local/bin:$PATH"
(cd hoodik && just setup)

if have flutter; then
  flutter precache --android
  flutter doctor -v || true
fi

if ! have go; then
  printf '%s\n' 'Go absent: requis seulement pour le futur driver Sentinel; installe Go >= 1.24 avant la Phase 6.'
fi
java -version 2>&1 | head -1

install -m 0755 scripts/start.sh ./start.sh
install -m 0755 scripts/stop.sh ./stop.sh
printf '\nSocle initialisé. Les services ne démarrent pas encore: la configuration Quadlet de déploiement doit être renseignée.\n'
printf 'Pour compiler Android: source %s/env.sh (JDK 17 requis par la spécification).\n' "$ROOT"
