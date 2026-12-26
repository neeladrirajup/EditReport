import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:finaltake/main.dart';
import 'package:finaltake/style.dart';
import 'package:finaltake/store.dart';

void main() {
  testWidgets('Welcome, visual shots and take editor layouts', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(393, 852);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final fonts = Platform.environment['FLUTTER_ROOT'];
    if (fonts != null) {
      final loader = FontLoader('Roboto');
      for (final w in ['Regular', 'Bold']) {
        final font = File(
          '$fonts/bin/cache/artifacts/material_fonts/Roboto-$w.ttf',
        );
        if (font.existsSync())
          loader.addFont(
            Future.value(ByteData.sublistView(font.readAsBytesSync())),
          );
      }
      await loader.load();
      final icons = FontLoader('MaterialIcons');
      icons.addFont(
        Future.value(
          ByteData.sublistView(
            File(
              '$fonts/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
            ).readAsBytesSync(),
          ),
        ),
      );
      await icons.load();
    }
    final dir = Directory.systemTemp.createTempSync();
    final db = Store(
      File(dir.path + '/demo.db'),
      File('assets/schema.sql').readAsStringSync(),
    );
    final root = ProviderContainer(overrides: [database.overrideWithValue(db)]);
    await root.read(records(('project', '')).future);
    Future<void> render(Widget page, String name) async {
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: root,
          child: RepaintBoundary(
            key: ValueKey(name),
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: theme(),
              home: page,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      if (Platform.environment['SCREENSHOTS'] == 'yes')
        await expectLater(
          find.byKey(ValueKey(name)),
          matchesGoldenFile('screens/$name.png'),
        );
    }

    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Text('prepare'))),
    );
    final ctx = tester.element(find.text('prepare'));
    await tester.runAsync(() async {
      for (final name in ['logo.png', for (int i = 0; i < 13; i++) '$i.webp']) {
        await precacheImage(AssetImage('assets/' + name), ctx);
      }
    });
    await tester.pump();
    await render(const LogPage(), 'Welcome');
    Future<void> tap(String name) async {
      expect(find.text(name), findsWidgets, reason: 'Expected button: ' + name);
      final target = find.text(name).last;
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    await tap('+ Create New Project');
    await tester.enterText(find.byType(TextFormField).first, 'first movie');
    for (int i = 1; i <= 3; i++) {
      await tester.enterText(find.byType(TextFormField).at(i), 'sample');
    }
    await tap('Continue');
    await tester.enterText(find.byType(TextFormField).at(1), 'neel');
    await tester.enterText(find.byType(TextFormField).at(2), 'hyd');
    await tap('Save');
    expect(find.text('FIRST MOVIE'), findsOneWidget);
    await tap('Details ›');
    await tap('Edit project');
    await tester.enterText(find.byType(TextFormField).first,'edited film');
    await tester.enterText(find.byType(TextFormField).at(1),'crescent films');
    await tap('Save changes');
    expect(find.text('EDITED FILM'),findsOneWidget);
    await tap('Details ›');
    expect(find.text('Crescent Films'),findsOneWidget);
    await tap('Edit shooting day');
    await tester.enterText(find.byType(TextFormField).at(1),'neel raju');
    await tap('Save changes');
    await tap('Details ›');
    expect(find.text('Neel Raju'),findsOneWidget);
    await tap('Change Location');
    await tester.enterText(find.descendant(of:find.byType(AlertDialog),matching:find.byType(TextField)),'film city');
    await tap('Change Location');
    expect(find.text('Film City'),findsWidgets);
    await tap('+ New Take');
    await tap('+ Add');
    await tester.enterText(
      find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ),
      'B',
    );
    await tap('Use camera');
    await tap('Save Take');
    expect(find.text('1 of 1 completed'), findsOneWidget);
    await tap('Cam B');
    await tap('Save changes');
    await tester.enterText(find.byType(TextField).first,'unknown place');
    await tester.pumpAndSettle();
    expect(find.text('No matching takes'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first,'FILM city');
    await tester.pumpAndSettle();
    await tap('Filters');
    await tester.tap(find.byType(DropdownButtonFormField<String>).at(1));
    await tester.pumpAndSettle();
    await tap('B');
    await tap('Apply filters');
    await tap('Newest first');
    await tap('Cam B');
    await tap('Save changes');
    expect(find.text('Oldest first'),findsOneWidget);
    expect(find.text('Filters (1)'),findsOneWidget);
    expect(find.text('FILM city'),findsOneWidget);
    await tap('Filters (1)');
    await tap('Clear filters');
    await tester.enterText(find.byType(TextField).first,'');
    await tester.pumpAndSettle();
    await tap('Cam B');
    await tester.tap(find.byTooltip('Delete'));
    await tester.pumpAndSettle();
    await tap('Delete take');
    await tap('Undo');
    expect(find.text('1 of 1 completed'), findsOneWidget);
    await tap('Reports');
    await tap('View report');
    expect(find.text('Report Preview'), findsOneWidget);
    await tap('Settings');
    expect(find.text('Start time'), findsOneWidget);
    await tap('Projects');
    await tap('Archive');
    await tap('Archive');
    await tap('Restore');
    await tester.pumpWidget(const SizedBox());
    await db.write(() async {
      await db.customStatement("UPDATE Settings SET current_project=NULL");
      for (final t in tables.reversed) {
        if (t != 'Settings') await db.customStatement('DELETE FROM ' + t);
      }
    });
    await db.project('', ['ONE MINUTE', 'Crescent Films', 'Arjun Rao', 'Ravi']);
    final p = (await db.rows('SELECT * FROM Projects')).single;
    await db.day(p['id'], '2026-12-26', 'Kiran', 'Hyderabad');
    final d = {
      ...(await db.rows('SELECT * FROM ShootingDays')).single,
      'location': 'Hyderabad',
    };
    final seed = <String, dynamic>{
      ...d,
      'projectName': 'ONE MINUTE',
      'camera': 'A',
      'card_number': 'A001',
      'clip_number': 'C004',
      'scene_number': '08',
      'take_number': '01',
      'description': 'Rishi reacts to Ria',
      'comments': 'Check sound',
      'shot': 'Reaction',
    };
    seed.remove('id');
    await db.take(p['id'], d['id'], seed);
    await db.take(p['id'], d['id'], {
      ...seed,
      'take_number': '02',
      'card_number': '',
      'clip_number': '',
      'comments': '',
    });
    await root.read(records(('take', d['id'] as String)).future);
    await render(LogPage(project: p, day: d), 'Takes');
    expect(find.text('1 of 2 completed'), findsOneWidget);
    await tester.tap(find.text('Pending 1'));
    await tester.pumpAndSettle();
    expect(find.text('Completed'), findsNothing);
    await tester.tap(find.text('All 2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('+ New Take'));
    await tester.pumpAndSettle();
    expect(find.text('New Take'), findsOneWidget);
    await tester.tap(find.text('Save as Pending'));
    await tester.pumpAndSettle();
    expect((await db.takes(d['id'])).length, 3);
    await render(Editor('take', seed, false), 'NewTake');
    await tester.tap(find.text('Reaction'));
    await tester.pumpAndSettle();
    expect(find.text('Select shot type'), findsOneWidget);
    if (Platform.environment['SCREENSHOTS'] == 'yes')
      await expectLater(
        find.byKey(const ValueKey('NewTake')),
        matchesGoldenFile('screens/Picker.png'),
      );
    await tester.tap(find.text('Master'));
    await tester.pumpAndSettle();
    expect(find.text('Master'), findsOneWidget);
    await tester.tap(find.text('Plan take · Clear Card and Clip'));
    await tester.pumpAndSettle();
    expect(find.text('Save as Pending'), findsOneWidget);
    tester.view.physicalSize = const Size(320, 660);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await render(LogPage(project: p, day: d), 'Compact');
    await tester.pumpWidget(const SizedBox());
    root.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });
}
