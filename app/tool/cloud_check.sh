#!/usr/bin/env bash
# Checks RecKip Vault's Firebase project setup with the values in lib/cloud/cloud_config.dart.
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
  code=$(call -X PATCH "$DOCS/users/$UID_" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -d '{"fields":{"check":{"stringValue":"ok"}}}')
  if [ "$code" = 200 ]; then ok "Firestore exists and an account can write its own copy"; else bad "Firestore write to own copy (database created? rules published?)" "$(cat /tmp/out.json)"; fi
  code=$(call "$DOCS/users/$UID_" -H "Authorization: Bearer $TOKEN")
  [ "$code" = 200 ] && ok "An account can read its own copy" || bad "Read own copy" "$(cat /tmp/out.json)"
  code=$(call -X PATCH "$DOCS/users/someone-else" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -d '{"fields":{"check":{"stringValue":"x"}}}')
  [ "$code" = 403 ] && ok "Rules block writing another account's copy" || bad "Rules should block other accounts (got $code). Paste firestore.rules into Firestore → Rules" "$(cat /tmp/out.json)"
  code=$(call -X PATCH "$DOCS/other/test" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -d '{"fields":{"check":{"stringValue":"x"}}}')
  [ "$code" = 403 ] && ok "Rules block everything else" || bad "Rules should block other collections (got $code)" "$(cat /tmp/out.json)"
  call -X DELETE "$DOCS/users/$UID_" -H "Authorization: Bearer $TOKEN" >/dev/null
fi

code=$(call -X POST "$DOCS/feedback?key=$KEY" -H 'Content-Type: application/json' -d "{\"fields\":{
  \"kind\":{\"stringValue\":\"feedback\"},\"name\":{\"stringValue\":\"Setup check\"},\"email\":{\"stringValue\":\"\"},
  \"message\":{\"stringValue\":\"Automatic setup check from the build. Safe to delete.\"},\"source\":{\"stringValue\":\"website\"},
  \"createdAt\":{\"timestampValue\":\"$(date -u +%Y-%m-%dT%H:%M:%SZ)\"}}}")
[ "$code" = 200 ] && ok "Website contact form can send messages" || bad "Contact form (feedback rule)" "$(cat /tmp/out.json)"
code=$(call "$DOCS/feedback?key=$KEY")
[ "$code" = 403 ] && ok "Contact messages can't be read from outside the console" || bad "Feedback should not be readable (got $code)" "$(cat /tmp/out.json)"

# ---- usernames and live shares (needs two more throwaway accounts)
signup() { call -X POST "$AUTH:signUp?key=$KEY" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$1\",\"password\":\"check-$RANDOM-pass\",\"returnSecureToken\":true}" >/dev/null; j "d['idToken']+' '+d['localId']"; }
read TB UB <<<"$(signup "setup-check-b-$(date +%s)@example.com")"
read TC UC <<<"$(signup "setup-check-c-$(date +%s)@example.com")"
if [ -n "$TOKEN" ] && [ -n "$TB" ] && [ -n "$TC" ]; then
  NAME="chk$(date +%s)"
  code=$(call -X POST "$DOCS/usernames?documentId=$NAME" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' \
    -d "{\"fields\":{\"uid\":{\"stringValue\":\"$UID_\"},\"pub\":{\"stringValue\":\"x\"}}}")
  [ "$code" = 200 ] && ok "A user can claim a username" || bad "Claim username" "$(cat /tmp/out.json)"
  code=$(call -X POST "$DOCS/usernames?documentId=$NAME" -H "Authorization: Bearer $TB" -H 'Content-Type: application/json' \
    -d "{\"fields\":{\"uid\":{\"stringValue\":\"$UB\"},\"pub\":{\"stringValue\":\"x\"}}}")
  [ "$code" != 200 ] && ok "A taken username can't be claimed again" || bad "Username taken twice" "$(cat /tmp/out.json)"
  code=$(call "$DOCS/usernames/$NAME" -H "Authorization: Bearer $TB")
  [ "$code" = 200 ] && ok "Signed-in users can look up a username" || bad "Look up username" "$(cat /tmp/out.json)"
  arr() { echo "{\"arrayValue\":{\"values\":[$(for v in "$@"; do printf '{"stringValue":"%s"},' "$v"; done | sed 's/,$//')]}}"; }
  SHARE="{\"fields\":{\"owner\":{\"stringValue\":\"$UID_\"},\"readers\":$(arr "$UID_" "$UB"),\"editors\":{\"arrayValue\":{}},\"gen\":{\"stringValue\":\"\"},\"chunks\":{\"integerValue\":\"0\"}}}"
  code=$(call -X POST "$DOCS/shares?documentId=chk-$NAME" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d "$SHARE")
  [ "$code" = 200 ] && ok "An owner can create a share" || bad "Create share" "$(cat /tmp/out.json)"
  code=$(call -X PATCH "$DOCS/shares/chk-$NAME/chunks/g-0" -H "Authorization: Bearer $TOKEN" -H 'Content-Type: application/json' -d '{"fields":{"s":{"stringValue":"x"}}}')
  [ "$code" = 200 ] && ok "The owner can upload shared content" || bad "Owner writes share content" "$(cat /tmp/out.json)"
  code=$(call "$DOCS/shares/chk-$NAME/chunks/g-0" -H "Authorization: Bearer $TB")
  [ "$code" = 200 ] && ok "The person it's shared with can read it" || bad "Recipient reads share content" "$(cat /tmp/out.json)"
  code=$(call -X POST "$DOCS:runQuery" -H "Authorization: Bearer $TB" -H 'Content-Type: application/json' \
    -d "{\"structuredQuery\":{\"from\":[{\"collectionId\":\"shares\"}],\"where\":{\"fieldFilter\":{\"field\":{\"fieldPath\":\"readers\"},\"op\":\"ARRAY_CONTAINS\",\"value\":{\"stringValue\":\"$UB\"}}}}}")
  [ "$code" = 200 ] && grep -q "chk-$NAME" /tmp/out.json && ok "The recipient finds the share in their list" || bad "Recipient lists shares" "$(cat /tmp/out.json)"
  code=$(call -X PATCH "$DOCS/shares/chk-$NAME/chunks/g-1" -H "Authorization: Bearer $TB" -H 'Content-Type: application/json' -d '{"fields":{"s":{"stringValue":"x"}}}')
  [ "$code" = 403 ] && ok "A view-only recipient can't change it" || bad "View-only recipient should be blocked (got $code)" "$(cat /tmp/out.json)"
  code=$(call "$DOCS/shares/chk-$NAME" -H "Authorization: Bearer $TC")
  [ "$code" = 403 ] && ok "Nobody else can read a share" || bad "Outsider should be blocked (got $code)" "$(cat /tmp/out.json)"
  code=$(call "$DOCS/shares/chk-$NAME/chunks/g-0" -H "Authorization: Bearer $TC")
  [ "$code" = 403 ] && ok "Nobody else can read shared content" || bad "Outsider should be blocked from content (got $code)" "$(cat /tmp/out.json)"
  call -X DELETE "$DOCS/shares/chk-$NAME/chunks/g-0" -H "Authorization: Bearer $TOKEN" >/dev/null
  code=$(call -X DELETE "$DOCS/shares/chk-$NAME" -H "Authorization: Bearer $TOKEN")
  [ "$code" = 200 ] && ok "The owner can stop sharing" || bad "Delete share" "$(cat /tmp/out.json)"
  call -X DELETE "$DOCS/usernames/$NAME" -H "Authorization: Bearer $TOKEN" >/dev/null
  for T in "$TB" "$TC"; do call -X POST "$AUTH:delete?key=$KEY" -H 'Content-Type: application/json' -d "{\"idToken\":\"$T\"}" >/dev/null; done
fi

code=$(call "https://www.googleapis.com/drive/v3/files?key=$KEY")
if grep -q "accessNotConfigured\|SERVICE_DISABLED\|has not been used" /tmp/out.json; then
  bad "Google Drive API is not turned on (Google Cloud console → APIs & Services → enable Google Drive API)" "$(head -c 300 /tmp/out.json)"
else
  # Without a real Google sign-in, Drive answers the same whether the API is on or off.
  echo "INFO  Google Drive API: can't be confirmed without a Google sign-in; check it's Enabled in Google Cloud console → APIs & Services"
fi

[ -n "$TOKEN" ] && call -X POST "$AUTH:delete?key=$KEY" -H 'Content-Type: application/json' -d "{\"idToken\":\"$TOKEN\"}" >/dev/null && echo "      (test account deleted)"
echo "RESULT: $pass passed, $fail failed"
