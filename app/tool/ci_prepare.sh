#!/usr/bin/env bash
# Shared CI setup: generate any missing native folders, apply RecKip's
# native settings, fetch packages and make icons.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter --version
flutter create --platforms=android,ios,web --org com.integrow --project-name reckip . > /dev/null
python3 tool/prepare_platforms.py
flutter pub get
dart run flutter_launcher_icons

