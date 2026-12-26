import 'dart:io';
import 'dart:convert';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:uuid/uuid.dart';

part 'work.dart';
part 'legacy.dart';

typedef Data = Map<String, dynamic>;
const uid = Uuid();
const shots = [
  'Establishing',
  'Master',
  'Suggestion Shot',
  'Insert',
  'Cutaway',
  'Reaction',
  'Detail',
  'Eyeline match',
  'Shot / Reverse shot',
  'Tracking',
  'Long take',
  'B-roll',
  'Plate',
];
bool complete(Data t) => [
  'card_number',
  'clip_number',
].every((k) => (t[k] ?? '').toString().trim().isNotEmpty);
String next(String s) => s.replaceFirstMapped(
  RegExp(r'\d+(?=\D*$)'),
  (m) => (BigInt.parse(m[0]!) + BigInt.one).toString().padLeft(m[0]!.length, '0'),
);

String availableClip(List<Data> history, String camera, String card) {
  final used = <String>{
    for(final t in history)
      if(complete(t) && t['camera'].toString().toUpperCase()==camera.toUpperCase() &&
         t['card_number'].toString().trim().toUpperCase()==card.trim().toUpperCase())
        t['clip_number'].toString().trim().toUpperCase(),
  };
  if(used.isEmpty) return 'C001';
  var candidate = next(used.first);
  if(candidate==used.first) candidate = 'C001';
  while(used.contains(candidate)) {
    candidate = next(candidate);
  }
  return candidate;
}

class Store extends GeneratedDatabase {
  final String schema;
  Store(File file, this.schema)
    : super(
        NativeDatabase(
          file,
          setup: (db) => db.execute('PRAGMA foreign_keys=ON'),
        ),
      );
  @override
  int get schemaVersion => 4;
  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      for (final s in schema.split(';')) {
        if (s.trim().isNotEmpty) await customStatement(s);
      }
      await customStatement(
        "INSERT INTO Settings(id,day_start,carry,revision) VALUES('app','06:00',1,1)",
      );
    },
    onUpgrade: (m, a, b) async =>
        throw StateError('Use a version 4 FinalTake backup'),
  );
  Future<List<Data>> rows(String q, [List<String> args = const []]) async =>
      (await customSelect(
        q,
        variables: args.map((s) => Variable.withString(s)).toList(),
      ).get()).map((r) => r.data).toList();
  Future<void> write(Future<void> Function() fn) => transaction(() async {
    await fn();
    await customStatement(
      'UPDATE Settings SET revision=revision+1,saved_ms=?',
      [DateTime.now().millisecondsSinceEpoch],
    );
  });
  Future<void> project(String id, List<String> fields) => write(() async {
    final values = [
      fields.first.toUpperCase(),
      ...fields.skip(1).map(titleCase),
    ];
    if (id.isEmpty) {
      await customStatement(
        'INSERT INTO Projects VALUES(?,(SELECT coalesce(max(position),-1)+1 FROM Projects),?,?,?,?,0,0)',
        [uid.v4(), ...values],
      );
    } else {
      await customStatement(
        'UPDATE Projects SET name=?,production=?,director=?,dop=? WHERE id=?',
        [...values, id],
      );
    }
  });
  Future<void> day(
    String p,
    String date,
    String by,
    String location,
  ) => write(() async {
    await customStatement(
      'INSERT INTO ShootingDays VALUES(?,?,(SELECT coalesce(max(position),-1)+1 FROM ShootingDays WHERE project_id=?),?,?) ON CONFLICT(project_id,shooting_date) DO UPDATE SET prepared_by=excluded.prepared_by',
      [uid.v4(), p, p, date, by],
    );
    final d =
        (await rows(
              'SELECT id FROM ShootingDays WHERE project_id=? AND shooting_date=?',
              [p, date],
            )).single['id']
            as String;
    await customStatement('INSERT OR IGNORE INTO Locations VALUES(?,?,?)', [
      uid.v4(),
      p,
      location,
    ]);
    final l = (await rows(
      'SELECT id FROM Locations WHERE project_id=? AND name=?',
      [p, location],
    )).single['id'];
    final visits = await rows(
      'SELECT location_id FROM LocationVisits WHERE day_id=? ORDER BY position DESC',
      [d],
    );
    if (visits.isEmpty || visits.first['location_id'] != l) {
      await customStatement(
        'INSERT INTO LocationVisits VALUES(?,?,?,?,(SELECT coalesce(max(position),-1)+1 FROM LocationVisits WHERE day_id=?),?)',
        [uid.v4(), p, d, l, d, DateTime.now().millisecondsSinceEpoch],
      );
    }
  });
  Future<List<Data>> takes(String d) => rows(
    '''SELECT t.*,c.name camera,s.name shot,l.name location FROM Takes t JOIN Cameras c ON c.id=t.camera_id LEFT JOIN ShotTypes s ON s.id=t.shot_type_id JOIN LocationVisits v ON v.id=t.visit_id JOIN Locations l ON l.id=v.location_id WHERE t.day_id=? ORDER BY t.position DESC''',
    [d],
  );
  Future<void> take(String p, String d, Data t) => write(() async {
    final cam = t['camera'] as String, shot = t['shot'] as String;
    await customStatement(
      'INSERT OR IGNORE INTO Cameras VALUES(?,?,?,(SELECT coalesce(max(position),-1)+1 FROM Cameras WHERE project_id=?))',
      [uid.v4(), p, cam, p],
    );
    await customStatement('INSERT OR IGNORE INTO ShotTypes VALUES(?,?)', [
      uid.v4(),
      shot,
    ]);
    final values = [
      (await rows('SELECT id FROM Cameras WHERE project_id=? AND name=?', [
        p,
        cam,
      ])).single['id'],
      (await rows('SELECT id FROM ShotTypes WHERE name=?', [
        shot,
      ])).single['id'],
      for (final k in [
        'scene_number',
        'take_number',
        'card_number',
        'clip_number',
        'description',
        'comments',
      ])
        t[k],
    ];
    if (t['id'] == null) {
      await customStatement(
        '''INSERT INTO Takes VALUES(?,?,?,(SELECT id FROM LocationVisits WHERE day_id=? ORDER BY position DESC LIMIT 1),?,?,(SELECT coalesce(max(position),-1)+1 FROM Takes WHERE day_id=?),?,?,?,?,?,?,?)''',
        [
          uid.v4(),
          p,
          d,
          d,
          ...values.take(2),
          d,
          ...values.skip(2),
          ist().toString().substring(11, 16),
        ],
      );
    } else {
      await customStatement(
        'UPDATE Takes SET camera_id=?,shot_type_id=?,scene_number=?,take_number=?,card_number=?,clip_number=?,description=?,comments=? WHERE id=? AND day_id=?',
        [...values, t['id'], d],
      );
    }
  });

  Future<void> backup(String file) => customStatement('VACUUM INTO ?', [file]);
  Future<void> restore(String file) async {
    final input = sql.sqlite3.open(file, mode: sql.OpenMode.readOnly);

    try {
      input.execute('PRAGMA trusted_schema=OFF');
      final reference = sql.sqlite3.openInMemory();
      try {
        reference.execute(schema);
        const query =
            "SELECT sql FROM sqlite_master WHERE name NOT GLOB 'sqlite_*' AND name!='android_metadata' ORDER BY name";
        String defs(sql.Database db) => db
            .select(query)
            .map((r) => r['sql'])
            .join(';')
            .replaceAll(RegExp(r'\s+'), ' ');
        final expected = defs(reference);
        final old = expected
            .replaceFirst(
              RegExp(r'CREATE UNIQUE INDEX completed_clip[^;]+;?'),
              '',
            )
            .replaceFirst(
              'UNIQUE(day_id,position), FOREIGN KEY(visit_id',
              'UNIQUE(day_id,position), UNIQUE(day_id,camera_id,card_number,clip_number), FOREIGN KEY(visit_id',
            );
        if (!((input.userVersion == 4 && defs(input) == expected) ||
                (input.userVersion == 3 && defs(input) == old)) ||
            input.select('PRAGMA integrity_check').single.values.first !=
                'ok' ||
            input.select('PRAGMA foreign_key_check').isNotEmpty ||
            input.select('SELECT * FROM Settings').length != 1)
          throw const FormatException('Invalid FinalTake database');
      } finally {
        reference.dispose();
      }
      final cfg = input.select('SELECT * FROM Settings').single;
      if (!validTime(cfg['day_start']) ||
          input
              .select('SELECT shooting_date FROM ShootingDays')
              .any((r) => !validDate(r['shooting_date'])))
        throw const FormatException('Invalid shooting date or time.');
      await write(() async {
        for (final t in tables.reversed) {
          await customStatement('DELETE FROM ' + t);
        }
        for (final t in tables) {
          for (final row in input.select('SELECT * FROM ' + t)) {
            await customStatement(
              'INSERT INTO ' +
                  t +
                  ' VALUES(' +
                  List.filled(row.length, '?').join(',') +
                  ')',
              row.values.toList(),
            );
          }
        }
        if ((await rows('PRAGMA foreign_key_check')).isNotEmpty)
          throw const FormatException();
        await customStatement(
          "INSERT INTO BackupHistory(event_ms,event) VALUES(?,'restore')",
          [DateTime.now().millisecondsSinceEpoch],
        );
      });
    } finally {
      input.dispose();
    }
  }
}
