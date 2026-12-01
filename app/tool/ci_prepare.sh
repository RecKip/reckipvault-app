#!/usr/bin/env bash
# Shared CI setup: generate any missing native folders, apply RecKip's
# native settings, fetch packages, make icons, and write env.json.
set -euo pipefail
cd "$(dirname "$0")/.."

flutter --version
flutter create --platforms=android,ios,web --org com.integrow --project-name reckip . > /dev/null
python3 tool/prepare_platforms.py
flutter pub get
dart run flutter_launcher_icons

# Server settings come from repository secrets (Settings → Secrets → Actions).
jq -n --arg u "${SUPABASE_URL:-}" --arg k "${SUPABASE_ANON_KEY:-}" \
  '{SUPABASE_URL: $u, SUPABASE_ANON_KEY: $k}' > env.json
if [ -z "${SUPABASE_URL:-}" ]; then
  echo "::warning::SUPABASE_URL secret not set — the app will show a 'not connected' screen."
fi
