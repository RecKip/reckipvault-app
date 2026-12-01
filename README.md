# RecKip — family records, reminders and business cards (web + Android + iPhone)

One Flutter codebase that runs as a website and as Android and iPhone apps. Same delivery setup as Ledgerly and PassKey Vault: GitHub Actions builds an Android APK release, an unsigned iPhone build, and deploys the website plus the web app to GitHub Pages.

**Storage:** everything is stored **on the device**. There's no account and no server. Phones use Hive files in the app's private folder; the web app uses the browser's IndexedDB. Data moves between devices with a backup file.

## Features
- **Design**: same look as PassKey Vault and Ledgerly: cool grey page, white cards, Space Grotesk + Inter (bundled), light / dark / match-device themes, bottom tabs on phones and a sidebar on wide screens. Tabs: Home, Reminders, Notes, Settings.
- **PIN lock**: 4 or 6-digit PIN set on first launch (stored only as a salted, stretched hash), optional Face ID / fingerprint, auto-lock after 0/1/5/15 minutes in the background, slow-down after 5 wrong tries, "Forgot PIN" lets you erase and restore a backup.
- **Settings**: your profile, change PIN, biometrics, auto-lock, lock now, appearance, reminder time, back up and restore, erase all data.
- **Home is about you**: your records, key documents, reminders and business cards; RecKip keeps a "me" profile automatically. Global search (people, records and their details, notes) at the top.
- **Profiles tab**: family members and **groups** (Home, Family, Business, Vehicle, Property) with members, for shared records like utility bills, deeds and home insurance. Profile pictures for everyone.
- **Share a profile** as a `.reckip` file: choose records and whether to include profile details, sensitive details (numbers, passwords), files, notes and photo; optional password encrypts it (PBKDF2 + AES-256-GCM). The other person imports it as a "Shared by …" profile; a newer file replaces the old copy. No server involved.
- **Records** in 24 categories (Identity, Email accounts, Logins and passwords, Wi-Fi networks, Bank accounts, Bank cards, Phone numbers, Utility bills, Subscriptions, Medical, Driving, Vehicle, Family, Insurance, Travel, Education, Employment, Property, Warranties, Legal, Memberships and loyalty, Tax, Pets, Other); each category's date means the right thing (card expiry, next due date, next renewal, filing deadline), each with its own fields, so a passport asks for its number and a lab report for the doctor. Issue and expiry dates. Sensitive numbers are masked until you tap to reveal.
- **Attachments**: add files, camera photos or gallery images right on the new-record form. Built-in viewer for photos (zoom), PDF, Word (.docx), Excel (.xlsx), CSV and text, swipe between files, and **Share** and **Download** on every file. Older .doc/.xls open in another app.
- **Key documents** card on Home: each person's national ID card, passport and licence in green, amber or red.
- **Reminders tab**: every expiry and custom reminder, grouped Overdue / Next 30 days / Next 3 months / Later, plus Completed with undo.
- **Phone notifications** at 9:00 on chosen days before expiry (90/60/30/14/7/1) and on the day, plus note reminders at their exact time.
- **Notes**: private or about a person, pin, colour, search, optional reminder date and time.
- **Business cards**: designer with live preview, logo, colours; share as QR code (scans into Contacts), .vcf contact file or image.
- **Back up and restore**: one JSON file with every record and attachment; restore by adding to or replacing what's on the device.
- **Lock**: Face ID / fingerprint on phones after 60 s in the background.

## Not in this version yet
- **Sync between devices / family sharing**: needs a server. The Supabase backend in `supabase/` (database schema, access rules, reminder emails) is kept for that, but the app doesn't use it now.
- **Apple Wallet / Google Wallet passes**: need a server to sign the pass. The pass builder in `supabase/functions/` is ready and tested for when the server comes back.
- **Encrypted backups**.

## Builds (GitHub Actions, on every push to `main`)
- **Android**: `.github/workflows/android-apk.yml` runs analysis and tests, builds a release APK signed with the committed test key (so each build installs over the last and keeps your data), and publishes it as a GitHub Release. Use your own private key for the Play Store.
- **iPhone**: `.github/workflows/ios.yml` builds an unsigned `.ipa` (install with Sideloadly / AltStore, or set up signing for TestFlight).
- **Website**: `.github/workflows/pages.yml` deploys `site/` at the root and the Flutter web app at `/app/`:
  - Website: https://fahadrazacc.github.io/reckip-app/
  - Web app: https://fahadrazacc.github.io/reckip-app/app/
  - Latest APK: https://github.com/fahadrazacc/reckip-app/releases/latest/download/RecKip.apk

**Screenshots**: `.github/workflows/screenshots.yml` renders the main screens (light, dark, wide) and publishes them on the `screenshots` branch.

The native `android/`, `ios/` and `web/` folders aren't committed: each build runs `flutter create` and then `app/tool/prepare_platforms.py`, which applies RecKip's settings (permissions, Face ID text, notification receivers, test signing key, plugin compile SDK, app name). Icons come from `app/assets/icon/` via flutter_launcher_icons.

## Run locally
```bash
cd app
flutter create --platforms=android,ios,web --org app --project-name reckip .
python3 tool/prepare_platforms.py
flutter pub get && dart run flutter_launcher_icons
flutter run              # phone or emulator
flutter run -d chrome    # web
flutter test --exclude-tags screenshots   # models, reminders, vCard, storage, backup
```

## Code map
- `app/lib/data/local_db.dart` – Hive boxes (rows as JSON, file bytes in a lazy box)
- `app/lib/data/repositories.dart` – people, records, attachments, notes, cards
- `app/lib/data/backup.dart` – backup file export / restore
- `app/lib/data/seed_categories.dart` – built-in categories and their fields
- `app/lib/core/notifications.dart` – on-device reminder scheduling
- `app/lib/core/file_actions*.dart` – download (web) or share sheet (phones)
- `app/lib/features/` – home, reminders, notes, profiles, records, cards, backup, lock
- `site/` – landing page and privacy page
- `supabase/` – server backend for later (not used by the app now)

### Record types
Settings → Record types (or **Manage** next to "Type of record" on the record form). Drag to reorder, tap to edit the name, icon, colour, what the date means, and the fields (text, long text, number, date, choice list, hidden, phone). Fields can be reordered too. Deleting a type moves its records to "Other", so no data is lost. Deleted built-in types can be restored from the menu. Custom types are included in backups and share files.

### Scan documents
On Android and iPhone, **Scan document** on a record opens the phone's own scanner (Google ML Kit / Apple VisionKit). It finds the page edges, crops and straightens the page, takes several pages, and saves them as one PDF on the record.
