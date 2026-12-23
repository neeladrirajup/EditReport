# FinalTake • SQLite preview

*From Action to Edit.*

This branch uses Android SQLiteOpenHelper. The HTML preview continues to use browser storage. The public installer on main predates this change.

## Android testing

Run Build-Preview.ps1 from PowerShell on the original Windows build machine. This offline script uses the existing EditReportTools folder and checks for the preview 8 signing certificate. It does not install anything. Export a backup before installing. This script has not been tested on Windows yet.

Run `gradle -PisolatedTest :app:assembleDebug` or download the FinalTake-SQLite-test artifact from the branch's Actions run. The separate test app cannot access existing projects. Back up all projects in the old app, keep the old app installed, then restore the JSON in the test app. Confirm Settings shows SQLite, verify project and take counts and check that new takes persist after a restart. Keep an independent backup before uninstalling any build.

For an in-place migration, build without the isolatedTest property and use the original signing identity and application ID. On first launch the app imports the existing editreport1 store in one transaction, checks the written records, and leaves the original copy intact. Once initialized, SQLite is authoritative. The old copy is not kept in sync. Backups remain unencrypted version 1 JSON.

## Storage design

The private finaltake.db contains a state revision and records for settings, projects, days, individual takes and drafts. Child records use ordinal paths to preserve order and duplicate names. Deleting a middle item can change subsequent paths. The UI still holds and compares the whole project model in memory. Only changed records are written in normal saves. Stale writers are rejected. A damaged database blocks startup instead of silently replacing data.

Run `node qa/sqlite.cjs` from the repository root with Node 24 for the SQL and adapter test. This simulates the Java bridge. Native migration, device storage pressure and performance still require Android testing.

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
