# FinalTake Flutter migration

Work in progress based on Android preview 2.0.5-ui.14. This directory is an independent Flutter client. Keep the original Android app and a separate export of your data. Do not use the Flutter preview as the only copy of a shooting report.

## Development

Start with a clean checkout when switching Android identifiers. Use Flutter 3.32.8 with Dart 3.8.1, JDK 17 and an Android SDK configured for Flutter. From this directory on Linux or macOS, run:

    sh bootstrap.sh
    python3 test/sql.py
    flutter analyze
    flutter test
    flutter run

The bootstrap generates stock Android and iOS shells in ignored folders. Android uses com.neelpenmetsa.labs.studio.finaltake and appears as FinalTake Studio. iOS builds require macOS, Xcode and signing. A debug installer is for testing only. Never commit signing material.

## Move existing projects into the test app

1. Export a backup from the original FinalTake app. Keep that app and a second copy of the backup.
2. Install FinalTake Studio separately. On the welcome screen choose Restore from Backup. For a populated installation use Settings, then Restore from backup.
3. Select a trusted FinalTake SQLite v4 or v3 backup, or a legacy version 1 JSON export. Confirm only after backing up the Studio database. Restore replaces all projects inside Studio, including archived projects, settings and drafts. A failed database import rolls back.
4. Compare project, date and take counts, then reopen the app. Verify a fresh Studio backup before relying on it. Backups are unencrypted.

## Implemented workflows

- Welcome, sample projects, project setup, editing, archiving, reopening and restoring projects.
- Shooting days based on IST, date corrections, rollover, carry forward, changed locations with visit history and report preparers.
- Scene and take steppers, camera selection and creation, clip suggestions, duplicate checks, searchable illustrated shots, descriptions, comments, draft recovery and deletion with undo.
- Progress counts, Pending and Completed status, search, filters and sort order.
- Day and location search, date range, inline report preview, selected results, all-project-day exports, PDF, print, Excel and CSV sharing.
- SQLite backups, import, and in-app backup reminders. Printing and sharing open the platform dialogs. PDF text uses Flutter font shaping and is rendered as page images.

## Test and release boundary

Run the SQL smoke test and Flutter tests above. Check native file selection, restore, share targets, printers, a long shoot, Telugu text, and lifecycle changes on devices. Test APKs use disposable signing credentials. Do not uninstall previous builds to resolve signature conflicts. Reuse a private signing identity for release builds. No signing key is included.
