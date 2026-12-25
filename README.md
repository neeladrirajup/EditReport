# FinalTake • Relational SQLite preview 2.0.5-ui.14

*From Action to Edit.*

This branch uses Android SQLiteOpenHelper. The HTML preview continues to use browser storage. The public installer on main predates this change.

## Android testing

Run Build-Preview.ps1 from PowerShell on the original Windows build machine. This offline script uses the existing EditReportTools folder and checks for the preview 8 signing certificate. It does not install anything. Export a backup before installing. The Windows preview build has been verified. Physical Android testing is pending.

Run `gradle -PisolatedTest :app:assembleDebug` or download the FinalTake-SQLite-test artifact from the branch's Actions run. The separate test app cannot access existing projects. Back up all projects in the old app, keep the old app installed, then restore the JSON in the test app. Confirm Settings shows SQLite, verify project and take counts and check that new takes persist after a restart. Keep an independent backup before uninstalling any build.

For an in-place migration, build without the isolatedTest property and use the original signing identity and application ID. After a verified migration, FinalTake removes the old editreport1 browser data. Android saves unencrypted SQLite .db backups up to 32 MiB and can import legacy JSON. The standalone HTML preview uses browser storage and JSON.

## Take planning

Leave Card or Clip blank to mark a take Pending. Enter both to mark it Completed. The log shows progress and filters by status. New Take and Edit Take include a searchable offline grid of 13 illustrated shot types.

## Storage design

The [schema](app/src/main/assets/schema.sql) creates eleven application tables in finaltake.db, schema version 4. Foreign keys are enabled on every Android connection. Use PRAGMA foreign_keys=ON in external tools.

| Table | Main relationship |
|---|---|
| Projects | Movie, production credits and archive status |
| ShootingDays | One report per project and date |
| Locations | Unique location names within each project |
| LocationVisits | Ordered visits to locations on a shooting day |
| Cameras | Cameras assigned to a project |
| ShotTypes | Shot labels used by takes |
| Takes | One row per take linked to a visit, camera and shot type |
| Drafts | Unfinished fields, with links to known projects, days and takes |
| Settings | Active project, preferences, last backup time and write revision |
| BackupHistory | Migration, restore and backup events |
| Attributes | Typed metadata linked to its owner |

Scene, take, card and clip numbers stay as text. Duplicate completed card/clip pairs on the same day and camera are rejected. All core fields use named columns. No media files are stored. The UI still reconstructs the full project model in memory. Settings and changed rows are saved together. Parent changes use deferred foreign keys. Stale revisions are refused. On migration from version 1 the old records and state tables are dropped only in the transaction that verifies imported rows. An interrupted upgrade can resume on next launch.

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
