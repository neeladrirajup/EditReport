# FinalTake

*From Action to Edit.*

**[Download FinalTake for Android · 2.0.5-ui.8 (APK)](https://raw.githubusercontent.com/neeladrirajup/EditReport/main/installer/FinalTake-2.0.5-ui.8.apk)**

Log scenes, takes, cameras, cards, clips and notes on set. Export shooting reports as PDF, Excel or CSV. Projects are stored locally on your device.

## Install on Android 8.0 or newer

1. Open the download link on your Android phone or tablet. If GitHub shows a file page, choose **Download raw file**.
2. Open **Files → Downloads** and tap **FinalTake-2.0.5-ui.8.apk**.
3. If prompted, allow installation from your browser or file manager only if you trust the download. Tap **Install** or **Update**. Turn off that permission afterward.
4. Open **FinalTake** and choose **Create New Project** or **Explore sample projects**.

This is a debug-signed test build. Back up your projects through Settings before updating. Earlier compatible previews can update in place. The original EditReport app has separate storage. If Android reports a conflict, keep your existing app installed until you have verified your backup. Backup files contain unencrypted project data.

[Check the APK SHA-256](installer/FinalTake-2.0.5-ui.8.apk.sha256) · [Download the HTML preview](https://raw.githubusercontent.com/neeladrirajup/EditReport/main/installer/FinalTake-2.0.5-ui.8.html)

## Build from source

Use JDK 17, Gradle 8.11.1 and the Android SDK with platform 35 and build tools 35.0.0. Set ANDROID_HOME or configure the SDK in Android Studio. From the repository root run `gradle :app:assembleDebug`. The output is `app/build/outputs/apk/debug/app-debug.apk`.

The preview application ID is `com.neelpenmetsa.editreport.preview`. Local and CI builds use their own debug keys and cannot update a build signed with a different key. Signing keys are excluded from this repository.

## Browser tests

With Node.js, Chrome and Python installed, run these commands from the root in a POSIX shell.

```sh
npm install --no-save --package-lock=false playwright
python -m pip install openpyxl pypdfium2 Pillow
mkdir -p qa/output/assets
cp app/src/main/assets/EditReport.html qa/output/assets/
cd qa/output
for test in regression names filters fast-entry restore-dates recovery; do
  node "../$test.cjs" || exit 1
done
python ../verify.py
```

Review results.json and the export checks. Tests use sample data in isolated browser contexts. Native file pickers, installation, sharing and printing require Android device testing.
