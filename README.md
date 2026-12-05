# RecKip Vault — family records, reminders and business cards (web + Android + iPhone)

One Flutter codebase that runs as a website and as Android and iPhone apps. Same delivery setup as RecKip Spend and RecKip Pass: GitHub Actions builds an Android APK release, an unsigned iPhone build, and deploys the website plus the web app to GitHub Pages.

**Storage:** everything is stored **on the device** (Hive files on phones, IndexedDB on the web). An account is optional: signing in turns on **encrypted sync** between devices. The synced data lives in **each user's own Google Drive** (RecKip Vault's private app folder); RecKip Vault's Firebase project only handles sign-in and a small pointer.

## Features
- **Design**: same look as RecKip Pass and RecKip Spend: cool grey page, white cards, Space Grotesk + Inter (bundled), light / dark / match-device themes, bottom tabs on phones and a sidebar on wide screens. Tabs: Home, Reminders, Notes, Settings.
- **First run** (same as RecKip Spend and RecKip Pass): **Get started** → create an account (email or Google, or use without one) → your name → create PIN → connect Google Drive → fingerprint/Face ID. **I already have an account** → sign in → your RecKip Vault PIN (your data comes back) → Google Drive. **Restore from a backup file** is there too.
- **PIN lock**: 4 or 6-digit PIN set on first launch (stored only as a salted, stretched hash), optional Face ID / fingerprint, auto-lock after 0/1/5/15 minutes in the background, slow-down after 5 wrong tries, "Forgot PIN" lets you erase and restore a backup.
- **Settings**, in this order: your profile, **Preferences** (appearance, reminder time), **Security** (PIN, biometrics, auto-lock, lock now), **Account** (email and username, sync, Google Drive backups, sharing; inside: Sync details, change password, sign out, delete cloud copy, delete account), **Your data** (back up and restore, erase), **About** (Share RecKip Vault, Feedback & contact).
- **Home is about you**: your records (pinned first, in the same order as on your profile page), key documents, reminders and business cards; RecKip Vault keeps a "me" profile automatically. Global search (people, records and their details, notes) at the top.
- **Profiles tab**: family members and **groups** (Home, Family, Business, Vehicle, Property) with members, for shared records like utility bills, deeds and home insurance. Profile pictures for everyone.
- **Share a profile live** with another RecKip Vault user by **username** (Share profile → Share with a RecKip Vault user). Per person: **View only** (optionally without sensitive details) or **Can edit**, changeable any time. They always see your latest changes; editors' changes sync back. Files up to 10 MB are included. **Settings → Sharing** lists what you share (and with whom) and what's shared with you. End-to-end encrypted: each account has an X25519 key pair; the share key is wrapped for the two people only.
- **Hand a profile over**: when sharing with **Can edit**, turn on **This is their own profile** (e.g. a profile you made for your spouse or child). When they install RecKip Vault and sign in, Home shows "@you made this profile for you". Tapping it makes that profile their own Home profile with all its records, instead of starting again. If their own profile is still empty, this one replaces it. You both keep editing it, and it stays theirs even if you stop sharing, because it's now also kept in their own Google Drive. Other sharing works as before.
- **Share a profile as a file** (`.reckipvault`), one-time: choose records and whether to include profile details, sensitive details (numbers, passwords), files, notes and photo; optional password encrypts it (PBKDF2 + AES-256-GCM). The other person imports it as a "Shared by …" profile; a newer file replaces the old copy. No server involved.
- **Records** in 24 categories (Identity, Email accounts, Logins and passwords, Wi-Fi networks, Bank accounts, Bank cards, Phone numbers, Utility bills, Subscriptions, Medical, Driving, Vehicle, Family, Insurance, Travel, Education, Employment, Property, Warranties, Legal, Memberships and loyalty, Tax, Pets, Other); each category's date means the right thing (card expiry, next due date, next renewal, filing deadline), each with its own fields, so a passport asks for its number and a lab report for the doctor. Issue and expiry dates. Sensitive numbers are masked until you tap to reveal.
- **Manage record types** (Settings → Record types, or **Manage** on the record form): create, rename, delete and drag to reorder types; set the icon, colour, what the date means, and the fields (text, long text, number, date, choice list, hidden, phone), which can be reordered too. Deleting a type moves its records to "Other"; deleted built-in types can be restored. Custom types are included in backups and share files.
- **Scan documents** (Android and iPhone): the phone's own scanner (Google ML Kit / Apple VisionKit) finds the page edges, crops and straightens, takes several pages, and saves them as one PDF on the record.
- **Attachments**: one **Add files** area on the record form and record page. On the web and desktop, drag files onto it or click to browse. On phones, tap it for one sheet with Scan document, Take photo, Photo library (several at once) and Files. Built-in viewer for photos (zoom), PDF, Word (.docx), Excel (.xlsx), CSV and text, swipe between files, and **Share** and **Download** on every file. Older .doc/.xls open in another app.
- **Key documents** on Home and Profiles: three equal tiles per person (ID card, passport, licence) in green, amber or red, with a bar showing how much of the validity is left; a missing one is an "Add" tile.
- **Order records**: sort by My order, Date (newest first), Expiry, Name or Recently changed (remembered), or **Reorder…** to drag them into your own order (per person and per record type). **Medical** records have a **Date** (today by default) and list newest first.
- **Pin records** with the star (on any list or the record itself): pinned records show first under "Pinned", then "All records", on Home, profiles and record-type pages.
- **Profile pages** open with a coloured header (photo, name, business cards, counts of records, expiring, cards and notes) and colourful detail tiles; **record-type pages** have a header in the type's colour with counts and the people in it, a filter by person, and sort/reorder.
- **Share RecKip Vault** (sidebar on the web, Settings → About on phones): QR code, invite link and share sheet, plus Android / iPhone / web links. **Feedback & contact** sends feedback, ideas, problems or questions to the `feedback` collection.
- **Sync status** at the bottom of the web sidebar, and on Home when sync needs you (sign in, PIN, approval, reconnect Google Drive). On the web, the Google Drive token is kept (encrypted) for its hour so a reload doesn't stop sync; when it runs out, tap the status to reconnect.
- **Reminders per record**: a **Reminders** switch under the dates. Off means no notifications, no listing in Reminders and no "expiring" counts, which suits past records kept for reference. It turns off by itself when a new record's date is already in the past.
- **Reminders tab**: every expiry (with reminders on) and custom reminder, grouped Overdue / Next 30 days / Next 3 months / Later, plus Completed with undo.
- **Phone notifications** at 9:00 on chosen days before expiry (90/60/30/14/7/1) and on the day, plus note reminders at their exact time.
- **Notes**: private or about a person, pin, colour, search, optional reminder date and time.
- **Business cards**: designer with live preview, logo, colours; share as QR code (scans into Contacts), .vcf contact file or image.
- **Back up and restore**: one JSON file with every record and attachment; restore by adding to or replacing what's on the device.
- **Lock**: Face ID / fingerprint on phones after 60 s in the background. On Android the app asks for the fingerprint sensor (a strong biometric) when one is set up, so phones that also have face unlock don't offer only face.

## Security
- **On the device:** everything (records, notes, files, settings, keys) is stored AES-256 encrypted. Phones keep the key in the Android Keystore / iOS Keychain; the web app locks it with your PIN (PBKDF2 600k + AES-GCM), so nothing opens before the PIN. Only the PIN check, lock timer and theme are unencrypted. Android app data is excluded from Android backups.
- **In the cloud:** a random data key encrypts everything; the cloud only stores it locked with your PIN using **Argon2id** (19 MiB, 2 passes). Sync needs a **6-digit PIN**. Keys locked by earlier versions (PBKDF2) still open and are re-locked with Argon2id.
- **Backup files:** protected with a password (Argon2id + AES-256-GCM) unless you choose otherwise.
- **New devices:** a new device must be **approved** from one you already use (or approves itself after 24 hours with no other device). Your devices get an alert on every new sign-in; **Account and sync → Your devices** lets you approve, decline, sign out a device, or sign it out and erase it. Alerts appear when the app is opened or comes back to the screen (no server push on the free plan).
- **Signing:** the Android build signs with a private key from GitHub secrets `ANDROID_KEYSTORE_BASE64` and `ANDROID_KEYSTORE_PASSWORD` (alias `reckip`, kept as is because it lives inside the private keystore); without them it falls back to the public test key and shows a warning. Both keys' SHA-1 are registered in Firebase.
- **Not yet:** email codes or authenticator-app MFA (needs Firebase's Blaze plan); an independent security review.

## Firebase (own project)

RecKip Vault has its **own Firebase projects in the RecKip Google Cloud org**: `reckip-vault-prod` ([console](https://console.firebase.google.com/project/reckip-vault-prod)), used by the app, and `reckip-vault-dev` for testing (free Spark plan; the old personal project `reckip-22a1f` is no longer used). They are kept separate from RecKip Spend (`reckip-spend-prod`) and RecKip Pass (`reckip-pass-prod`) so each app can be managed, billed and handed over on its own. Sign-in, rules and the contact form follow the same pattern in all three; RecKip Vault differs in keeping the synced data in each user's own Google Drive:

| What | Where |
|---|---|
| Sign-in (email/password, Google) | Firebase Authentication (called over its REST API, so the same code runs on Android, iPhone and web) |
| Pointer for sync | Firestore `users/{uid}`: Drive file id of the latest copy, Google account of that Drive, PIN-wrapped key. No records or files |
| Synced data (records, notes, settings, files) | **the user's own Google Drive**, RecKip Vault's hidden app folder: `reckip-vault-sync-{gen}.bin` (encrypted snapshot) and `reckip-vault-file-{id}.bin` (each encrypted attachment) |
| Google Drive backups | the Drive app folder, files named `reckip-vault-backup-*` (newest 10 kept) |
| Usernames | Firestore `usernames/{name}`: uid and public key (claim once, can't be changed) |
| Live shares | Firestore `shares/{id}` (one per profile and person; readers = the two of them), with `chunks/` and `files/` (up to 10 MB each), all encrypted with a key only those two can derive |
| Website contact form | Firestore `feedback` |
| Website + web app | GitHub Pages (like RecKip Spend and RecKip Pass); also Firebase Hosting at `https://reckip-vault-prod.web.app` if the `FIREBASE_SERVICE_ACCOUNT` secret is added |

Config: `app/lib/cloud/cloud_config.dart` (public identifiers only; access is controlled by the rules, and everything is encrypted first).

**Encryption.** A random 256-bit data key encrypts everything with AES-256-GCM on the device. The cloud only stores that key wrapped with your 6-digit PIN (Argon2id). Changing the PIN re-wraps the key; other devices keep syncing and ask for the new PIN once. A new device signs in, enters the account's PIN, and that PIN becomes its PIN too.

**Sync.** Three-way merge by row (`app/lib/cloud/merge.dart`): a change on one side wins; if both sides changed a row the newer `updated_at` wins; an edit beats a delete. Changes upload 4 s after you stop editing; other devices check every 2 minutes and when the app comes back to the foreground. Every device must connect the same Google account's Drive (the app checks). Email users sign in with email and connect Google Drive once; Google users grant Drive at sign-in. On the web, Google gives the app a 1-hour Drive permission, so after reloading the page the web app may ask you to tap **Reconnect Google Drive**.

### Setup (done)
1. **Firestore rules** (`firestore.rules`): each user reads and writes only `users/{uid}` and below; `usernames` can be looked up by signed-in users and claimed once; a `shares` document is visible only to its two people, managed by the owner, and an editor may only update its content; `feedback` is create-only with field checks; everything else is denied.
2. **Authentication**: Email/Password and Google providers enabled; `reckip.github.io` added to authorized domains. Google Drive API enabled (sync storage and backups). The web OAuth client allows `https://reckip.github.io`, `https://reckip-vault-prod.firebaseapp.com` and `http://localhost`.
3. **Android app** `com.reckip.vault` registered with the SHA-1 of the private signing key (`32:DD:F3:86:54:8E:9E:01:9C:3E:02:F6:96:FE:CD:FB:C7:13:87:32`) and of the old test key (`7A:46:72:BA:…:9A:10`). If you later use Google Play App Signing, add Google's app-signing SHA-1 too.
4. **iPhone app** `com.reckip.vault` registered; its client ID is in the config, and the build adds the Google sign-in URL scheme.
5. **Check**: `.github/workflows/cloud-check.yml` runs `app/tool/cloud_check.sh` whenever the config or rules change. It signs up throwaway accounts and checks sign-in, Firestore and the rules (own copy, usernames, live shares: owner, recipient, view-only, outsider), the contact form and the Drive API, then deletes the accounts.

Read contact form messages in Firestore Database → `feedback`.

## Not in this version yet
- **Apple Wallet / Google Wallet passes**: need a server to sign the pass. The pass builder in `supabase/functions/` is ready and tested for when the server comes back.

## Builds (GitHub Actions, on every push to `main`)
- **Android**: `.github/workflows/android-apk.yml` runs analysis and tests, builds a release APK signed with the private key from the GitHub secrets (falls back to the public test key without them), and publishes it as a GitHub Release.
- **iPhone**: `.github/workflows/ios.yml` builds an unsigned `.ipa` (install with Sideloadly / AltStore, or set up signing for TestFlight).
- **Website**: `.github/workflows/pages.yml` deploys `site/` at the root and the Flutter web app at `/app/`:
  - Website: https://reckip.github.io/reckipvault-app/
  - Web app: https://reckip.github.io/reckipvault-app/app/
  - Latest APK: https://github.com/RecKip/reckipvault-app/releases/latest/download/RecKip-Vault.apk

**Screenshots**: `.github/workflows/screenshots.yml` renders the main screens (light, dark, wide) and publishes them on the `screenshots` branch.

The native `android/`, `ios/` and `web/` folders aren't committed: each build runs `flutter create` and then `app/tool/prepare_platforms.py`, which applies RecKip Vault's settings (permissions, Face ID text, notification receivers, test signing key, plugin compile SDK, app name). Icons come from `app/assets/icon/` via flutter_launcher_icons.

## Run locally
```bash
cd app
flutter create --platforms=android,ios,web --org com.reckip --project-name reckip_vault .
# tool/prepare_platforms.py then sets the store ID to com.reckip.vault
python3 tool/prepare_platforms.py
flutter pub get && dart run flutter_launcher_icons
flutter run              # phone or emulator
flutter run -d chrome    # web
flutter test --exclude-tags screenshots   # models, reminders, vCard, storage, backup
```

## Code map
- `app/lib/data/local_db.dart` – encrypted Hive boxes (rows as JSON, file bytes in a lazy box), device key
- `app/lib/data/repositories.dart` – people, records, attachments, notes, cards
- `app/lib/data/backup.dart` – backup file export / restore
- `app/lib/data/seed_categories.dart` – built-in record types, copied to the device on first run
- `app/lib/core/scan.dart` – document scanner (to PDF)
- `app/lib/cloud/` – Firebase sign-in (REST), encryption, sync and merge, Google Drive storage (`drive_api.dart`) and backups
- `firestore.rules`, `firebase.json` – Firestore rules and Firebase Hosting config
- `app/lib/core/notifications.dart` – on-device reminder scheduling
- `app/lib/core/file_actions*.dart` – download (web) or share sheet (phones)
- `app/lib/features/` – home, reminders, notes, profiles, records, cards, backup, lock
- `site/` – landing page and privacy page
- `supabase/` – earlier server backend, not used (Firebase replaced it)

