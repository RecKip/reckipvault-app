#!/usr/bin/env bash
# Checks RecKip's Firebase project setup with the values in lib/cloud/cloud_config.dart.
# Creates a throwaway account, checks Firestore and its rules, then deletes the account.
set -u
cd "$(dirname "$0")/.."
CFG=lib/cloud/cloud_config.dart
KEY=$(sed -n "s/.*apiKey = '\([^']*\)'.*/\1/p" $CFG)
PROJECT=$(sed -n "s/.*projectId = '\([^']*\)'.*/\1/p" $CFG)
[ -z "$KEY" ] && { echo "No apiKey in $CFG"; exit 0; }
AUTH=https://identitytoolkit.googleapis.com/v1/accounts
DOCS=https://firestore.googleapis.com/v1/projects/$PROJECT/databases/\(default\)/documents
pass=0; fail=0
ok()  { echo "PASS  $1"; pass=$((pass+1)); }
bad() { echo "FAIL  $1"; echo "      $2" | head -c 600; echo; fail=$((fail+1)); }
call() { curl -s -o /tmp/out.json -w "%{http_code}" "$@"; }
j() { python3 -c "import json;d=json.load(open('/tmp/out.json'));print($1)" 2>/dev/null; }

EMAIL="setup-check-$(date +%s)@example.com"
code=$(call -X POST "$AUTH:signUp?key=$KEY" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$EMAIL\",\"password\":\"check-$RANDOM-pass\",\"returnSecureToken\":true}")
if [ "$code" = 200 ]; then
  ok "Email/Password sign-in is turned on"
  TOKEN=$(j "d['idToken']"); UID_=$(j "d['localId']")
else
  bad "Email/Password sign-in" "$(cat /tmp/out.json)"; TOKEN=""
fi

code=$(call -X POST "$AUTH:createAuthUri?key=$KEY" -H 'Content-Type: application/json' \
  -d '{"providerId":"google.com","continueUri":"http://localhost"}')
if [ "$code" = 200 ] && [ -n "$(j "d.get('authUri','')")" ]; then ok "Google sign-in is turned on"; else bad "Google sign-in" "$(cat /tmp/out.json)"; fi

if [ -n "$TOKEN" ]; then
  code=$(call -X PATCH "$DOCS/reckip/$UID_" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -d '{"fields":{"check":{"stringValue":"ok"}}}')
  if [ "$code" = 200 ]; then ok "Firestore exists and an account can write its own copy"; else bad "Firestore write to own copy (database created? rules published?)" "$(cat /tmp/out.json)"; fi
  code=$(call "$DOCS/reckip/$UID_" -H "Authorization: Bearer $TOKEN")
  [ "$code" = 200 ] && ok "An account can read its own copy" || bad "Read own copy" "$(cat /tmp/out.json)"
  code=$(call -X PATCH "$DOCS/reckip/someone-else" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -d '{"fields":{"check":{"stringValue":"x"}}}')
  [ "$code" = 403 ] && ok "Rules block writing another account's copy" || bad "Rules should block other accounts (got $code). Paste firestore.rules into Firestore → Rules" "$(cat /tmp/out.json)"
  code=$(call -X PATCH "$DOCS/other/test" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -d '{"fields":{"check":{"stringValue":"x"}}}')
  [ "$code" = 403 ] && ok "Rules block everything else" || bad "Rules should block other collections (got $code)" "$(cat /tmp/out.json)"
  call -X DELETE "$DOCS/reckip/$UID_" -H "Authorization: Bearer $TOKEN" >/dev/null
fi

code=$(call -X POST "$DOCS/feedback?key=$KEY" -H 'Content-Type: application/json' -d "{\"fields\":{
  \"kind\":{\"stringValue\":\"feedback\"},\"name\":{\"stringValue\":\"Setup check\"},\"email\":{\"stringValue\":\"\"},
  \"message\":{\"stringValue\":\"Automatic setup check from the build. Safe to delete.\"},\"source\":{\"stringValue\":\"website\"},
  \"createdAt\":{\"timestampValue\":\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}}}")
[ "$code" = 200 ] && ok "Website contact form can send messages" || bad "Contact form (feedback rule)" "$(cat /tmp/out.json)"
code=$(call "$DOCS/feedback?key=$KEY")
[ "$code" = 403 ] && ok "Contact messages can't be read from outside the console" || bad "Feedback should not be readable (got $code)" "$(cat /tmp/out.json)"

code=$(call "https://www.googleapis.com/drive/v3/files?key=$KEY")
if grep -q "accessNotConfigured\|SERVICE_DISABLED\|has not been used" /tmp/out.json; then
  bad "Google Drive API is not turned on (Google Cloud console → APIs & Services → enable Google Drive API)" "$(head -c 300 /tmp/out.json)"
else ok "Google Drive API is turned on"; fi

[ -n "$TOKEN" ] && call -X POST "$AUTH:delete?key=$KEY" -H 'Content-Type: application/json' -d "{\"idToken\":\"$TOKEN\"}" >/dev/null && echo "      (test account deleted)"
echo "RESULT: $pass passed, $fail failed"
