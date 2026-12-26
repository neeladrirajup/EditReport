# FinalTake Flutter migration

Work in progress based on Android preview 2.0.5-ui.14. This directory is an independent Flutter client. Keep the original Android app and a separate export of your data. Do not use the Flutter preview as the only copy of a shooting report.

## Development

Use Flutter 3.32.8 with Dart 3.8.1, JDK 17 and an Android SDK configured for Flutter. From this directory on Linux or macOS, run:

    sh bootstrap.sh
    python3 test/sql.py
    flutter analyze
    flutter test
    flutter run

The bootstrap generates stock Android and iOS shells in ignored folders. Android uses com.neelpenmetsa.labs.classic.finaltake and appears as FinalTake Classic. iOS builds require macOS, Xcode and signing. A debug installer is for testing only. Never commit signing material.

## Data transfer

Use a disposable copy of a FinalTake ui.14 SQLite v4 .db export. On the Projects screen use the overflow menu and select Restore backup. Restore replaces the Flutter database after confirmation. Verify project, day and take counts, reopen the application, then export and restore a second copy. Android's existing private database stays separate.

Drift uses the existing relational schema, including settings, drafts, history and typed attributes. The Flutter UI currently exposes only a subset of those tables. Files are unencrypted. Only use trusted backups.

## Current scope

- Project creation and editing, shooting days and location visits, camera and take entry, Pending and Completed filters, search, order reversal and illustrated shot selection.
- SQLite v4 snapshot export and transactional import. Daily CSV, XLSX and PDF exports use the visible take list.
- The SQL smoke test checks real SQLite queries independently. The Dart integration test covers saving, rollback, restoring and generating reports. Neither replaces Android testing.

## Before release

Validate Android and iOS builds, fonts for Telugu PDF output, original report layout and large files. Port legacy JSON and older database migration, draft autosave, archive management, deletion and undo, detailed filters, reminders, basic settings expansion, per-camera clip suggestions, sharing and printing. Verify all original UI workflows and data on devices before switching installers. Keep existing Android builds on their current signing identity.
