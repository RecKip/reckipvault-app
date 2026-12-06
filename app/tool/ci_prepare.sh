#!/usr/bin/env bash
# Shared CI setup: generate any missing native folders, apply RecKip Vault's
# native settings, fetch packages and make icons.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter --version
flutter create --platforms=android,ios,web --org com.reckip --project-name reckip_vault . > /dev/null
python3 tool/prepare_platforms.py
flutter pub get
dart run flutter_launcher_icons
dart run flutter_native_splash:create

