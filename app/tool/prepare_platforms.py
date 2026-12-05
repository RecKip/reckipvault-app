#!/usr/bin/env python3
"""Apply RecKip Vault's native settings to the Android / iOS / web folders.

Run from app/ after `flutter create --platforms=android,ios,web --org com.reckip --project-name reckip_vault .`
Safe to run repeatedly: every change checks whether it's already there.
"""
import glob
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
changed = []


def edit(path, fn):
    p = ROOT / path
    if not p.exists():
        sys.exit(f"prepare_platforms: {path} not found (did flutter create run?)")
    old = p.read_text()
    new = fn(old)
    if new != old:
        p.write_text(new)
        changed.append(path)


def once(text, marker, transform):
    return text if marker in text else transform(text)


# ---------------------------------------------------------------- Android
def manifest(t):
    t = t.replace('android:label="reckip_vault"', 'android:label="RecKip Vault"')
    # Encrypted data can't be restored without its Keystore key (which Android
    # never backs up), so keep the app's files out of Android backups.
    t = once(t, "android:allowBackup", lambda s: s.replace('android:label="RecKip Vault"', 'android:label="RecKip Vault"\n        android:allowBackup="false"', 1))
    perms = """    <uses-permission android:name="android.permission.INTERNET"/>
    <uses-permission android:name="android.permission.USE_BIOMETRIC"/>
    <uses-permission android:name="android.permission.CAMERA"/>
    <uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
    <uses-permission android:name="android.permission.RECEIVE_BOOT_COMPLETED"/>
"""
    t = once(t, "USE_BIOMETRIC", lambda s: s.replace("    <application", perms + "    <application", 1))
    receivers = """        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationReceiver" />
        <receiver android:exported="false" android:name="com.dexterous.flutterlocalnotifications.ScheduledNotificationBootReceiver">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED"/>
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED"/>
                <action android:name="android.intent.action.QUICKBOOT_POWERON"/>
                <action android:name="com.htc.intent.action.QUICKBOOT_POWERON"/>
            </intent-filter>
        </receiver>
"""
    t = once(t, "ScheduledNotificationReceiver", lambda s: s.replace("    </application>", receivers + "    </application>", 1))
    views = """        <intent>
            <action android:name="android.intent.action.VIEW"/>
            <data android:scheme="https"/>
        </intent>
"""
    if "<queries>" in t:
        t = once(t, 'android:scheme="https"', lambda s: s.replace("<queries>\n", "<queries>\n" + views, 1))
    else:
        t = once(t, 'android:scheme="https"', lambda s: s.replace("</manifest>", "    <queries>\n" + views + "    </queries>\n</manifest>", 1))
    return t


edit("android/app/src/main/AndroidManifest.xml", manifest)

# MainActivity: FlutterFragmentActivity (needed by local_auth) plus a small
# fingerprint channel that asks Android for a *strong* biometric. With "any
# biometric", phones with face unlock often show only face; this offers the
# fingerprint sensor (and Class 3 face, e.g. Pixel).
MAIN_ACTIVITY = """package {pkg}

import androidx.biometric.BiometricManager
import androidx.biometric.BiometricManager.Authenticators.BIOMETRIC_STRONG
import androidx.biometric.BiometricPrompt
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {{
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {{
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "reckip_vault/fingerprint").setMethodCallHandler {{ call, result ->
            when (call.method) {{
                "available" -> result.success(
                    BiometricManager.from(this).canAuthenticate(BIOMETRIC_STRONG) == BiometricManager.BIOMETRIC_SUCCESS
                )
                "authenticate" -> {{
                    var done = false
                    val prompt = BiometricPrompt(this, ContextCompat.getMainExecutor(this),
                        object : BiometricPrompt.AuthenticationCallback() {{
                            override fun onAuthenticationSucceeded(r: BiometricPrompt.AuthenticationResult) {{
                                if (!done) {{ done = true; result.success(true) }}
                            }}
                            override fun onAuthenticationError(code: Int, msg: CharSequence) {{
                                if (!done) {{ done = true; result.success(false) }}
                            }}
                        }})
                    val info = BiometricPrompt.PromptInfo.Builder()
                        .setTitle(call.argument<String>("title") ?: "Unlock")
                        .setNegativeButtonText(call.argument<String>("cancel") ?: "Use PIN")
                        .setAllowedAuthenticators(BIOMETRIC_STRONG)
                        .build()
                    prompt.authenticate(info)
                }}
                else -> result.notImplemented()
            }}
        }}
    }}
}}
"""

for kt in glob.glob(str(ROOT / "android/app/src/main/kotlin/**/MainActivity.kt"), recursive=True):
    rel = str(pathlib.Path(kt).relative_to(ROOT))

    def main_activity(t):
        if "reckip_vault/fingerprint" in t:
            return t
        pkg = re.search(r"^package\s+([\w.]+)", t, re.M).group(1)
        return MAIN_ACTIVITY.format(pkg=pkg)

    edit(rel, main_activity)

gradle = ROOT / "android/app/build.gradle.kts"
if not gradle.exists():
    sys.exit("prepare_platforms: expected android/app/build.gradle.kts (Kotlin DSL) from a current Flutter")


# Store IDs (permanent once uploaded). flutter create makes com.reckip.reckip_vault;
# the Kotlin namespace keeps that name so MainActivity's package still matches.
APP_ID = "com.reckip.vault"


def app_gradle(t):
    t = re.sub(r'applicationId\s*=\s*"[^"]*"', f'applicationId = "{APP_ID}"', t)
    t = once(t, "isCoreLibraryDesugaringEnabled",
             lambda s: re.sub(r"compileOptions\s*\{", "compileOptions {\n        isCoreLibraryDesugaringEnabled = true", s, count=1))
    t = re.sub(r"minSdk\s*=\s*flutter\.minSdkVersion", "minSdk = maxOf(flutter.minSdkVersion, 24)", t)
    signing = """    signingConfigs {
        // Private key: GitHub secrets ANDROID_KEYSTORE_BASE64 + ANDROID_KEYSTORE_PASSWORD
        // (the workflow writes the file and sets RECKIP_VAULT_KEYSTORE). Without them the
        // public test key in the repo is used, so local builds still work.
        create("test") {
            storeFile = file("../../tool/reckip-vault-test.jks")
            storePassword = "reckip-vault-test"
            keyAlias = "reckip-vault"
            keyPassword = "reckip-vault-test"
            storeType = "pkcs12"
        }
        create("upload") {
            val ks = System.getenv("RECKIP_VAULT_KEYSTORE")
            if (ks != null) {
                storeFile = file(ks)
                storePassword = System.getenv("RECKIP_VAULT_KEYSTORE_PASSWORD")
                keyAlias = System.getenv("RECKIP_VAULT_KEY_ALIAS") ?: "reckip"
                keyPassword = System.getenv("RECKIP_VAULT_KEYSTORE_PASSWORD")
                storeType = "pkcs12"
            }
        }
    }

"""
    t = once(t, 'create("test")', lambda s: re.sub(r"(\n\s*buildTypes\s*\{)", "\n" + signing.rstrip("\n") + r"\1", s, count=1))
    t = t.replace('signingConfig = signingConfigs.getByName("debug")',
                  'signingConfig = signingConfigs.getByName(if (System.getenv("RECKIP_VAULT_KEYSTORE") != null) "upload" else "test")')
    t = once(t, "desugar_jdk_libs",
             lambda s: s.rstrip() + '\n\ndependencies {\n    coreLibraryDesugaring("com.android.tools:desugar_jdk_libs:2.1.4")\n    implementation("androidx.biometric:biometric:1.1.0")\n    implementation("androidx.core:core:1.13.1")\n}\n')
    return t


edit("android/app/build.gradle.kts", app_gradle)

edit("android/build.gradle.kts", lambda t: once(t, "plugin_sdk.gradle",
     lambda s: 'apply(from = "../tool/plugin_sdk.gradle")\n\n' + s))

# ---------------------------------------------------------------- iOS
def plist(t):
    t = re.sub(r"(<key>CFBundleDisplayName</key>\s*<string>)[^<]*(</string>)", r"\1RecKip Vault\2", t)
    keys = """	<key>NSFaceIDUsageDescription</key>
	<string>Unlock RecKip Vault with Face ID.</string>
	<key>NSCameraUsageDescription</key>
	<string>Take photos of your documents.</string>
	<key>NSPhotoLibraryUsageDescription</key>
	<string>Attach photos to your records.</string>
	<key>ITSAppUsesNonExemptEncryption</key>
	<false/>
"""
    return once(t, "NSFaceIDUsageDescription", lambda s: re.sub(r"</dict>\s*</plist>\s*$", keys + "</dict>\n</plist>\n", s))


edit("ios/Runner/Info.plist", plist)

edit("ios/Runner.xcodeproj/project.pbxproj", lambda t: re.sub(
    r"PRODUCT_BUNDLE_IDENTIFIER = [A-Za-z0-9_.-]+?(\.RunnerTests)?;",
    lambda m: f"PRODUCT_BUNDLE_IDENTIFIER = {APP_ID}{m.group(1) or ''};", t))

# Google sign-in on iPhone needs the iOS client's reversed id as a URL scheme.
_cfg = (ROOT / "lib/cloud/cloud_config.dart").read_text()
_ios_client = (re.search(r"iosClientId = '([^']*)'", _cfg) or [None, ""])[1]
if _ios_client:
    _scheme = ".".join(reversed(_ios_client.split(".")))

    def google_scheme(t):
        block = f"""	<key>GIDClientID</key>
	<string>{_ios_client}</string>
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleURLSchemes</key>
			<array><string>{_scheme}</string></array>
		</dict>
	</array>
"""
        return once(t, "GIDClientID", lambda s: re.sub(r"</dict>\s*</plist>\s*$", block + "</dict>\n</plist>\n", s))

    edit("ios/Runner/Info.plist", google_scheme)


def app_delegate(t):
    t = once(t, "import UserNotifications", lambda s: s.replace("import Flutter", "import Flutter\nimport UserNotifications", 1))
    hook = """    UNUserNotificationCenter.current().delegate = self as UNUserNotificationCenterDelegate
"""
    t = once(t, "UNUserNotificationCenter.current().delegate",
             lambda s: re.sub(r"(\n)([ \t]*return super\.application\(application, didFinishLaunchingWithOptions)", r"\1" + hook + r"\2", s, count=1))
    if "UNUserNotificationCenter.current().delegate" not in t:
        print("prepare_platforms: WARNING could not hook notifications into AppDelegate.swift")
    return t


edit("ios/Runner/AppDelegate.swift", app_delegate)

# ---------------------------------------------------------------- Web
edit("web/index.html", lambda t: re.sub(r"<title>[^<]*</title>", "<title>RecKip Vault</title>", t)
     .replace('content="A new Flutter project."', 'content="RecKip Vault — every record, for everyone you care about."')
     .replace('content="reckip_vault"', 'content="RecKip Vault"'))
edit("web/manifest.json", lambda t: t.replace('"name": "reckip_vault"', '"name": "RecKip Vault"')
     .replace('"short_name": "reckip_vault"', '"short_name": "RecKip Vault"')
     .replace('"description": "A new Flutter project."', '"description": "Every record, for everyone you care about."'))

# flutter create adds a counter-app test that doesn't apply to RecKip Vault.
sample = ROOT / "test/widget_test.dart"
if sample.exists() and "MyApp" in sample.read_text():
    sample.unlink()
    changed.append("test/widget_test.dart (removed)")

print("prepare_platforms: updated", ", ".join(changed) if changed else "nothing (already applied)")
