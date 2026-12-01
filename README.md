# RecKip

Every record, for everyone you care about. One Flutter codebase for **web, Android and iOS**, backed by **Supabase** (Postgres, Auth, Storage).

## What's in the MVP

- Email sign-in and sign-up, password reset
- **People**: you, your spouse, children, parents… with DOB, blood group and an emergency contact
- **Records** in 13 ready-made categories (Identity, Medical, Driving, Vehicle, Family, Insurance, Travel, Education, Employment, Property, Warranties, Legal, Other). Each category has its own field template, so a passport asks for different fields than a lab report.
- **Attachments**: upload any file (image, PDF, Word, Excel) or take a photo. Files sit in a private bucket and open through short-lived signed links.
- **Key documents** card on Home: each person's CNIC, passport and driving licence with expiry status (green = valid, amber = within 90 days, red = expired, "+ Add" = missing)
- **Reminders tab**: one timeline of every document expiry plus your own reminders, grouped Overdue / Next 30 days / Next 3 months / Later, filterable by Documents or Notes. Notes can be marked done from here.
- **Phone notifications**: on Android and iOS, alerts fire at 9:00 on each chosen day before expiry (90/60/30/14/7/1) and on the expiry day itself, plus at the exact time of note reminders. Tapping one opens the record or note. (Web relies on the email reminders.)
- **Email reminders** (optional): generated on the server, sent by the `send-reminders` function
- **Business cards**: design cards for any person (work, personal…): colour, logo, title, company, phones, email, website, LinkedIn, address, with a live preview. Share a card as a **QR code** (scans straight into Contacts), a **contact file** (.vcf) or an **image**, or **add it to Apple Wallet or Google Wallet**. The wallet pass carries the same details and QR code.
- **Notes tab**: free-form notes with search, pinning, colours, and filters by person. A note can be private ("Just me") or about a person, in which case it shows on their page and is visible to anyone that person is shared with. Any note can carry a reminder date and time, which is how you add custom reminders ("Pay token tax", "Book vaccination").
- **Sharing**: share a person with another RecKip user as a viewer or an editor
- **Security**: row-level security on every table and on storage, a biometric/PIN lock on mobile (after 60 s in the background), masked secret fields with tap-to-reveal
- Search across titles and notes, browse by category, light and dark themes, a responsive layout for web

## Project layout

```
reckip/
├── supabase/
│   ├── migrations/
│   │   ├── 20261124000001_init.sql            # tables, RLS, storage, reminders, sharing RPCs
│   │   ├── 20261124000002_seed_categories.sql # 13 categories with field templates
│   │   ├── 20261201000003_notes_reminders.sql # notes table + RLS, note reminders
│   │   └── 20261201000004_business_cards.sql  # business cards + RLS
│   └── functions/
│       ├── send-reminders/index.ts            # emails pending reminders (Resend)
│       ├── wallet-pass/index.ts               # Apple .pkpass + Google Wallet links for business cards
│       └── _shared/wallet.ts, default_icons.ts # pass builders (signing, vCard, Google objects)
└── app/                                       # Flutter app
    ├── pubspec.yaml
    ├── env.example.json
    ├── lib/
    │   ├── main.dart, app.dart
    │   ├── core/        env, router (auth redirect + tabs), theme, notifications
    │   ├── models/      Profile, Category/FieldDef, VaultRecord, Attachment
    │   ├── data/        repositories (Supabase calls) + Riverpod providers
    │   ├── widgets/     shared tiles, badges, date field
    │   └── features/
    │       ├── auth/      sign in / sign up
    │       ├── shell/     bottom tabs (phone) / side rail (tablet, web)
    │       ├── home/      dashboard, key documents, search, category list
    │       ├── reminders/ expiry + note reminder timeline
    │       ├── notes/     notes list and editor
    │       ├── cards/     business card view, editor, wallet + share actions
    │       ├── profiles/  person view, add/edit, share sheet
    │       ├── records/   record view (attachments), add/edit with dynamic fields
    │       └── lock/      biometric lock gate
    └── test/        models_test.dart, alerts_test.dart, vcard_test.dart
```

## Data model

| Table | Purpose |
|---|---|
| `profiles` | A person. `owner_id` = the account that created them |
| `profile_shares` | Gives another user `viewer` or `editor` access to a person |
| `categories` | System categories (`owner_id` null) plus user-made ones; `field_schema` is JSON |
| `records` | One item. Template values go in `fields` (jsonb), alongside issue/expiry dates and `remind_days` |
| `attachments` | File metadata; the bytes live in the `vault` bucket at `{profile_id}/{record_id}/{uuid}-{name}` |
| `notes` | Free-form notes; `profile_id` null = private to the owner; optional `remind_at` and `is_done` |
| `business_cards` | Business cards per person; `pass_serial` identifies its Apple/Google pass so re-adding updates it |
| `reminders` | Rows generated by `generate_due_reminders()` for record expiries and note reminders (used for email) |
| `expiring_records` (view) | Records expiring within 90 days, with the RLS of the caller |

Access rules: the **owner** can do everything, an **editor** can add or change records and files (but can't delete the person or re-share them), and a **viewer** can only read. These were tested against Postgres 16 with three users (owner, shared user and stranger).

## Setup

### 1. Supabase
1. Create a project at supabase.com.
2. Apply the migrations, using either the CLI:
   ```bash
   supabase link --project-ref YOUR_REF
   supabase db push
   ```
   or by pasting both SQL files, in order, into the SQL editor.
3. **Database → Extensions**: enable `pg_cron`, then run:
   ```sql
   select cron.schedule('reckip-reminders', '*/15 * * * *', $$ select public.generate_due_reminders(); $$);
   ```
4. Optional email reminders:
   ```bash
   supabase functions deploy send-reminders --no-verify-jwt
   supabase secrets set RESEND_API_KEY=re_xxx REMINDER_FROM="RecKip <reminders@yourdomain.com>"
   ```
   Then call it every 15 minutes with `pg_net`, or from any cron service.
5. **Auth → URL configuration**: add your web URL and the deep link you'll use for password reset.

### 1b. Wallet passes (business cards)
Deploy the function: `supabase functions deploy wallet-pass`. It reads the caller's login, so only people who can see a card can create a pass for it.

**Apple Wallet** (needs a paid Apple Developer account):
1. Go to developer.apple.com → Certificates, IDs & Profiles → Identifiers → **Pass Type IDs**, and create one, e.g. `pass.com.integrow.reckip.card`.
2. Create a **Pass Type ID Certificate** for it (upload a CSR from Keychain Access), download it, open it in Keychain, and export it as a `.p12` file.
3. Convert it to PEM:
   ```bash
   openssl pkcs12 -in pass.p12 -clcerts -nokeys -out pass-cert.pem -legacy
   openssl pkcs12 -in pass.p12 -nocerts -nodes -out pass-key.pem -legacy
   ```
4. Download Apple's **WWDR G4** intermediate certificate (apple.com/certificateauthority) and run `openssl x509 -inform DER -in AppleWWDRCAG4.cer -out wwdr.pem`.
5. Set the secrets:
   ```bash
   supabase secrets set APPLE_PASS_TYPE_ID=pass.com.integrow.reckip.card APPLE_TEAM_ID=YOURTEAMID \
     APPLE_ORG_NAME="RecKip" APPLE_PASS_CERT_PEM="$(cat pass-cert.pem)" \
     APPLE_PASS_KEY_PEM="$(cat pass-key.pem)" APPLE_WWDR_PEM="$(cat wwdr.pem)"
   ```
Tapping **Add to Apple Wallet** on an iPhone opens a short-lived link to the signed `.pkpass`, and iOS shows the "Add" sheet. On a Mac, Safari does the same.

**Google Wallet**:
1. Go to pay.google.com/business/console → **Google Wallet API**, and note your **Issuer ID**.
2. In Google Cloud, enable the **Google Wallet API**, create a **service account**, and download its JSON key.
3. In the Wallet console → Users, invite the service account email as a **Developer**.
4. Set the secrets (`private_key` comes from the JSON):
   ```bash
   supabase secrets set GOOGLE_ISSUER_ID=3388000000000000000 GOOGLE_SA_EMAIL=wallet@yourproject.iam.gserviceaccount.com \
     GOOGLE_SA_PRIVATE_KEY="$(jq -r .private_key key.json)" GOOGLE_ORIGINS=https://your-web-app.com
   ```
New issuer accounts start in **demo mode**: only test accounts you add in the console can save passes until you request publishing access.

Before publishing to the stores, replace the plain black wallet buttons with Apple's and Google's official "Add to Wallet" badge artwork, which their brand guidelines require.

### 2. Flutter app
```bash
cd app
flutter create --platforms=android,ios,web --project-name reckip --org com.integrow .
flutter pub get
cp env.example.json env.json      # fill in SUPABASE_URL and SUPABASE_ANON_KEY
flutter run --dart-define-from-file=env.json              # mobile
flutter run -d chrome --dart-define-from-file=env.json    # web
```
`flutter create .` only adds the missing platform folders and keeps the existing `lib/` and `test/`. If it adds `test/widget_test.dart`, delete it, because it references the template's `MyApp`.

### 3. Platform permissions (one-time)
**Android**:
- `android/app/src/main/AndroidManifest.xml`, inside `<manifest>`:
  ```xml
  <uses-permission android:name="android.permission.USE_BIOMETRIC"/>
  <uses-permission android:name="android.permission.CAMERA"/>
  <queries><intent><action android:name="android.intent.action.VIEW"/><data android:scheme="https"/></intent></queries>
  ```
- `MainActivity.kt` must extend `FlutterFragmentActivity` (needed by `local_auth`):
  ```kotlin
  import io.flutter.embedding.android.FlutterFragmentActivity
  class MainActivity : FlutterFragmentActivity()
  ```
- In `android/app/build.gradle.kts` (needed by notifications):
  ```kotlin
  android {
      compileSdk = 35
      defaultConfig { minSdk = 23 }
      compileOptions { isCoreLibraryDesugaringEnabled = true }
  }
  dependencies { coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4") }
  ```
- Also add inside `<manifest>`: `<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>` and `<uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>`, and inside `<application>` the two receivers from the flutter_local_notifications README (`ScheduledNotificationReceiver`, `ScheduledNotificationBootReceiver`) so reminders survive a phone restart.

**iOS**: in `ios/Runner/Info.plist` add:
```xml
<key>NSFaceIDUsageDescription</key><string>Unlock RecKip with Face ID</string>
<key>NSCameraUsageDescription</key><string>Take photos of your documents</string>
<key>NSPhotoLibraryUsageDescription</key><string>Attach photos to your records</string>
```
and in `ios/Runner/AppDelegate.swift`, inside `didFinishLaunchingWithOptions`, so alerts also show while the app is open:
```swift
if #available(iOS 10.0, *) {
  UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
}
```

## Roadmap

- **v2**: client-side (end-to-end) encryption of files, OCR auto-fill from ID/licence photos (ML Kit / Apple Vision), server push (FCM) for web and shared family members, an emergency card on the lock screen, custom categories in the UI, image thumbnails, attachments on notes
- **v3**: time-limited share links with PIN for doctors and agents, full-text search inside PDFs, a medical timeline, an offline encrypted cache, export to a PDF bundle
