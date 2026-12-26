import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:finaltake/store.dart';
import 'package:finaltake/reports.dart';

void main() {
  test('Avoid existing clips across gaps and preserve prefixes and suffixes',(){
    final rows = <Data>[
      for(final clip in ['c008a','C009A','C010A'])
        {'card_number':'a001','camera':'A','clip_number':clip},
    ];
    expect(availableClip(rows,'A','A001'),'C011A');
    expect(availableClip(rows,'B','A001'),'C001');
    expect(availableClip(rows,'A','A002'),'C001');
    expect(availableClip([{'card_number':'A','camera':'A','clip_number':'TXT'}],'A','A'),'C001');
    expect(next('C99999999999999999999'),'C100000000000000000000');
  });
  test(
    'Version 4 planning, completion, duplicate rollback and restore',
    () async {
      final dir = await Directory.systemTemp.createTemp();
      final db = Store(
        File(dir.path + '/test.db'),
        File('assets/schema.sql').readAsStringSync(),
      );
      try {
        await db.project('', ['Example', 'Company', 'Director', 'DOP']);
        final p =
            (await db.rows('SELECT * FROM Projects')).single['id'] as String;
        await db.day(p, '2026-12-26', 'Neel', 'Hyderabad');
        final d =
            (await db.rows('SELECT * FROM ShootingDays')).single['id']
                as String;
        final t = {
          'camera': 'A',
          'shot': 'Tracking',
          'scene_number': '08',
          'take_number': '01',
          'card_number': '',
          'clip_number': '',
        };
        await db.take(p, d, t);
        await db.take(p, d, {...t, 'take_number': '02'});
        final initial = await db.takes(d);
        expect(initial.where(complete), isEmpty);
        final done = {
          ...initial.first,
          'card_number': 'A001',
          'clip_number': 'C004',
        };
        await db.take(p, d, done);
        await expectLater(
          db.take(p, d, {...done, 'id': null}),
          throwsA(anything),
        );
        final path = dir.path + '/copy.db';
        await db.backup(path);
        await db.project('', ['Other', '', '', '']);
        await db.restore(path);
        expect((await db.rows('SELECT * FROM Projects')).length, 1);
        final rows = await db.takes(d);
        expect(rows.length, 2);
        expect(rows.where(complete).length, 1);
        for (final f in ['pdf', 'xlsx', 'csv']) {
          expect(await report(f, 'Test', rows), isNotEmpty);
        }
      } finally {
        await db.close();
        await dir.delete(recursive: true);
      }
    },
  );
}
