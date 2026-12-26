import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:finaltake/store.dart';
import 'package:finaltake/reports.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

void main() {
  late Store db;
  late Directory dir;
  late String schema;
  setUp(() async {
    dir = Directory.systemTemp.createTempSync();
    schema = File('assets/schema.sql').readAsStringSync();
    db = Store(File(dir.path + '/db'), schema);
    await db.prefs();
  });
  tearDown(() async {
    await db.close();
    dir.deleteSync(recursive: true);
  });
  testWidgets(
    'Multi-page print report includes long notes and multiple dates',
    (tester) async {
      final bytes = await tester.runAsync(
        () => printSheets(
          {'name': 'Film'},
          [
            {'shooting_date': '2025-01-01'},
            {'shooting_date': '2025-01-02'},
          ],
          [
            for (int i = 0; i < 12; i++)
              {
                'scene_number': '01',
                'take_number': i.toString(),
                'date': '2025-01-01',
                'location': 'Hyd',
                'camera': 'B',
                'card_number': '',
                'clip_number': '',
                'comments': i == 0 ? 'long text ' * 400 : 'తెలుగు',
                'visit_id': 'a',
              },
          ],
        ),
      );
      expect(ascii.decode(bytes!.take(4).toList()), '%PDF');
    },
  );
  test(
    'Indian Standard Time, carry forward, reminder and archived selection',
    () async {
      final at = DateTime.utc(2026, 12, 26, 0, 29);
      expect(today('06:00', at), '2026-12-25');
      expect(today('06:00', at.add(const Duration(minutes: 1))), '2026-12-26');
      await db.project('', ['my film', 'camelCase films', 'neel p', 'dp']);
      final p = (await db.projects()).single;
      expect(p['name'], 'MY FILM');
      await db.setting('current_project', p['id']);
      await db.day(p['id'], '2026-12-24', 'Kiran', 'Hyd');
      expect((await db.ensure(p['id'], at: at))['location'], 'Hyd');
      await db.setting('carry', 0);
      expect(
        (await db.ensure(
          p['id'],
          at: at.add(const Duration(days: 1)),
        ))['location'],
        '',
      );
      await db.setting('remind', 1);
      final now = DateTime.utc(2026, 12, 26, 16);
      expect(reminderDue(await db.prefs(), now), true);
      await db.setting('reminded_date', '2026-12-26');
      expect(reminderDue(await db.prefs(), now), false);
      await db.archive(p['id'], true);
      expect((await db.prefs())['current_project'], isNull);
      await db.archive(p['id'], false);
      expect((await db.projects()).single['archived'], 0);
    },
  );
  test(
    'v1 JSON, unknown fields, drafts, locations, failed restores and undo',
    () async {
      final t = {
        'id': 't1',
        'camera': 'A',
        'scene': '01',
        'take': '02',
        'card': 'A1',
        'clip': 'C001',
        'type': 'Tracking',
        'notes': 'తెలుగు',
        'visit': 0,
        'metadata': [true, 2.5],
      };
      final old = {
        'version': 1,
        'current': 'p1',
        'start': '06:00',
        'carry': true,
        'drafts': {
          'p1:2025-01-20:new': {'scene': '12', 'notes': 'unfinished'},
        },
        'projects': [
          {
            'id': 'p1',
            'name': 'TEST',
            'production': 'ABC',
            'days': [
              {
                'date': '2025-01-20',
                'visits': [
                  {'name': 'Street', 'at': null},
                  {'name': 'Room', 'at': 120},
                ],
                'by': 'Neel',
                'takes': [t],
              },
            ],
          },
        ],
      };
      final json = jsonEncode(old);
      await db.legacy(json);
      final d = (await db.days('p1')).single;
      expect(d['location'], 'Room');
      expect((await db.takes(d['id'])).single['location'], 'Street');
      expect(
        (await db.rows('SELECT * FROM Drafts')).single['comments'],
        'unfinished',
      );
      final changed = {
        ...d,
        'location': 'room two',
        'prepared_by': 'neel',
        'shooting_date': '2025-01-21',
      };
      await db.daily('p1', changed);
      expect((await db.days('p1')).single['location'], 'Room Two');
      expect((await db.takes(d['id'])).single['location'], 'Street');
      expect(
        (await db.rows('SELECT * FROM Drafts')).single['draft_key'],
        'p1:2025-01-21:new',
      );
      await db.day('p1', '2025-01-21', 'Neel', 'Street');
      final v = {
        'project_id': 'p1',
        'day_id': d['id'],
        'draft_key': 'p1:2025-01-21:new',
        'camera': 'A',
        'shot': 'Tracking',
        'scene_number': '02',
        'take_number': '01',
        'card_number': '',
        'clip_number': '',
        'comments': 'changed',
      };
      await db.draft(v);
      await db.close();
      db = Store(File(dir.path + '/db'), schema);
      expect(
        (await db.rows('SELECT * FROM Drafts')).single['comments'],
        'changed',
      );
      await db.take('p1', d['id'], v);
      await db.clearDraft(v['draft_key']);
      expect(await db.rows('SELECT * FROM Drafts'), isEmpty);
      final removed = await db.removeTake('t1');
      expect(await db.rows('SELECT * FROM Attributes'), isEmpty);
      await db.undo(removed);
      expect((await db.rows('SELECT * FROM Attributes')).length, 3);
      expect((await db.takes(d['id'])).last['comments'], 'తెలుగు');
      for (final invalid in [
        '{}',
        json.replaceAll('2025-01-20', '2025-02-29'),
        json.replaceAll('"visit":0', '"visit":12'),
      ]) {
        await expectLater(db.legacy(invalid), throwsA(anything));
        expect((await db.takes(d['id'])).length, 2);
      }
      final csv = utf8.decode(
        await report('csv', 'Test', [
          {'production': 'ABC', 'comments': '=SUM(1)', 'location': 'Street'},
        ]),
      );
      expect(csv, contains('ABC'));
      expect(csv, contains("'=SUM"));
    },
  );
  test('retained SQLite v3 and corrupt restoration', () async {
    final path = dir.path + '/old.db';
    final src = sqlite.sqlite3.open(path);
    src.execute(
      schema
          .replaceAll(RegExp(r'CREATE UNIQUE INDEX completed_clip[^;]+;'), '')
          .replaceFirst(
            'UNIQUE(day_id,position),\n FOREIGN KEY(visit_id',
            'UNIQUE(day_id,position), UNIQUE(day_id,camera_id,card_number,clip_number),\n FOREIGN KEY(visit_id',
          ),
    );
    src.execute(
      "INSERT INTO Settings(id,day_start,carry,revision) VALUES('app','06:30',1,1)",
    );
    src.userVersion = 3;
    src.dispose();
    await db.restore(path);
    expect((await db.prefs())['day_start'], '06:30');
    File(path).writeAsStringSync('bad');
    await expectLater(db.restore(path), throwsA(anything));
    expect((await db.prefs())['day_start'], '06:30');
  });
}
