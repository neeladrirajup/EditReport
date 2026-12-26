part of 'store.dart';

DateTime ist([DateTime? at]) =>
    (at ?? DateTime.now()).toUtc().add(const Duration(hours: 5, minutes: 30));
String ymd(DateTime date) => date.toIso8601String().substring(0, 10);
String today(String start, [DateTime? at]) {
  final d = ist(at);
  return ymd(
    d.subtract(
      Duration(
        days: d.toIso8601String().substring(11, 16).compareTo(start) < 0
            ? 1
            : 0,
      ),
    ),
  );
}

bool validDate(String s) =>
    RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(s) &&
    !s.startsWith('0000') &&
    DateTime.tryParse(s) != null &&
    ymd(DateTime.parse(s)) == s;
bool validTime(String s) => RegExp(r'^([01]\d|2[0-3]):[0-5]\d$').hasMatch(s);
String titleCase(String s) => s.trim().replaceAllMapped(
  RegExp(r"(^|[\s.'(/-])[a-z]"),
  (m) => m[0]!.toUpperCase(),
);
const draftFields = [
  'scene_number',
  'take_number',
  'camera',
  'card_number',
  'clip_number',
  'shot',
  'description',
  'comments',
];
const draftCols =
    'scene_number,take_number,camera,card_number,clip_number,shot_type,description,comments';
const tables = [
  'Projects',
  'ShootingDays',
  'Locations',
  'LocationVisits',
  'Cameras',
  'ShotTypes',
  'Takes',
  'Drafts',
  'Settings',
  'BackupHistory',
  'Attributes',
];
const dayQuery = '''SELECT d.*,
 (SELECT l.name FROM LocationVisits v JOIN Locations l ON v.location_id=l.id WHERE v.day_id=d.id ORDER BY v.position DESC LIMIT 1) location,
 (SELECT group_concat(name,' · ') FROM (SELECT DISTINCT l.name FROM LocationVisits v JOIN Locations l ON v.location_id=l.id WHERE v.day_id=d.id ORDER BY v.position)) stops,
 (SELECT count(*) FROM Takes WHERE day_id=d.id) total,
 (SELECT count(distinct scene_number) FROM Takes WHERE day_id=d.id) scenes,
 (SELECT count(distinct camera_id) FROM Takes WHERE day_id=d.id) cameras
 FROM ShootingDays d WHERE d.project_id=? ORDER BY shooting_date DESC''';
String draftKey(Data d, String? id) =>
    [d['project_id'], d['shooting_date'], id ?? 'new'].join(':');
bool reminderDue(Data s, DateTime now) {
  final day = ymd(ist(now));
  return s['remind'] == 1 &&
      s['reminded_date'] != day &&
      today(s['reminder_time'] ?? '20:00', now) == day &&
      (s['last_backup_ms'] == null ||
          ymd(ist(DateTime.fromMillisecondsSinceEpoch(s['last_backup_ms']))) !=
              day);
}

extension Workflow on Store {
  Future<Data> prefs() async => (await rows('SELECT * FROM Settings')).single;
  Future<void> setting(String col, Object? v) {
    if (!{
      'day_start',
      'carry',
      'remind',
      'reminder_time',
      'reminded_date',
      'current_project',
    }.contains(col))
      throw ArgumentError();
    return write(
      () => customStatement('UPDATE Settings SET ' + col + '=?', [v]),
    );
  }

  Future<void> backedUp() => write(() async {
    final stamp = DateTime.now().millisecondsSinceEpoch;
    await customStatement('UPDATE Settings SET last_backup_ms=?', [stamp]);
    await customStatement(
      "INSERT INTO BackupHistory(event_ms,event) VALUES(?,'backup_saved')",
      [stamp],
    );
  });
  Future<List<Data>> days(String p) => rows(dayQuery, [p]);
  Future<List<Data>> projects() => rows(
    '''SELECT p.*,(SELECT count(*) FROM Takes WHERE project_id=p.id) total,(SELECT count(*) FROM ShootingDays WHERE project_id=p.id) days FROM Projects p ORDER BY position DESC''',
  );
  Future<void> archive(String id, bool flag) => write(() async {
    await customStatement('UPDATE Projects SET archived=? WHERE id=?', [
      flag ? 1 : 0,
      id,
    ]);
    if (flag)
      await customStatement(
        'UPDATE Settings SET current_project=NULL WHERE current_project=?',
        [id],
      );
  });
  Future<Data> ensure(String p, {DateTime? at}) async {
    final s = await prefs(), date = today(s['day_start'], at);
    final list = await days(p);
    final found = list.where((r) => r['shooting_date'] == date).firstOrNull;
    if (found != null) return found;
    final previous = s['carry'] == 1
        ? list.where((r) => date.compareTo(r['shooting_date']) > 0).firstOrNull
        : null;
    await day(
      p,
      date,
      previous?['prepared_by'] ?? '',
      previous?['location'] ?? '',
    );
    return (await days(p)).firstWhere((r) => r['shooting_date'] == date);
  }

  Future<void> daily(String p, Data v) => write(() async {
    final date = v['shooting_date'] as String;
    if (!validDate(date) ||
        today((await prefs())['day_start']).compareTo(date) < 0)
      throw const FormatException('Choose today or an earlier shooting date.');
    final duplicate = await rows(
      'SELECT id FROM ShootingDays WHERE project_id=? AND shooting_date=?',
      [p, date],
    );
    if (duplicate.isNotEmpty && duplicate.first['id'] != v['id'])
      throw const FormatException('A report exists for this date.');
    final name = titleCase(v['location']), by = titleCase(v['prepared_by']);
    if (v['id'] == null) {
      await day(p, date, by, name);
      return;
    }
    final String d = v['id'];
    await customStatement(
      'UPDATE ShootingDays SET shooting_date=?,prepared_by=? WHERE id=?',
      [date, by, d],
    );
    await customStatement(
      "UPDATE Drafts SET draft_key=?||':'||coalesce(take_id,'new') WHERE day_id=?",
      [p + ':' + date, d],
    );
    await customStatement('INSERT OR IGNORE INTO Locations VALUES(?,?,?)', [
      uid.v4(),
      p,
      name,
    ]);
    final l = (await rows(
      'SELECT id FROM Locations WHERE project_id=? AND name=?',
      [p, name],
    )).single['id'];
    final visits = await rows(
      'SELECT id FROM LocationVisits WHERE day_id=? ORDER BY position DESC',
      [d],
    );
    if (visits.isEmpty) {
      await day(p, date, by, name);
    } else {
      await customStatement(
        'UPDATE LocationVisits SET location_id=? WHERE id=?',
        [l, visits.first['id']],
      );
    }
  });
  Future<void> draft(Data v) => write(() async {
    final key = v['draft_key'];
    if (key == null) return;
    await customStatement(
      'INSERT INTO Drafts(id,draft_key,project_id,day_id,take_id,' +
          draftCols +
          ') VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(draft_key) DO UPDATE SET ' +
          draftCols.split(',').map((k) => k + '=excluded.' + k).join(','),
      [
        uid.v4(),
        key,
        v['project_id'],
        v['day_id'],
        v['id'],
        for (final k in draftFields) v[k],
      ],
    );
  });
  Future<void> clearDraft(String? key) async {
    if (key == null) return;
    await write(() async {
      final ds = await rows('SELECT id FROM Drafts WHERE draft_key=?', [key]);
      for (final d in ds) {
        await dropAttributes('draft_id', d['id']);
      }
      await customStatement('DELETE FROM Drafts WHERE draft_key=?', [key]);
    });
  }

  Future<List<Data>> dropAttributes(String col, String id) async {
    if (col != 'draft_id' && col != 'take_id') throw ArgumentError();
    final found = await rows(
      'WITH RECURSIVE tree AS (SELECT * FROM Attributes WHERE ' +
          col +
          '=? UNION SELECT a.* FROM Attributes a JOIN tree ON a.parent_id=tree.id) SELECT * FROM tree',
      [id],
    );
    for (final row in found) {
      await customStatement('DELETE FROM Attributes WHERE id=?', [row['id']]);
    }
    return found;
  }

  Future<Data> removeTake(String id) => transaction(() async {
    final item = (await rows('SELECT * FROM Takes WHERE id=?', [id])).single;
    final attrs = await dropAttributes('take_id', id);
    for (final d in await rows('SELECT draft_key FROM Drafts WHERE take_id=?', [
      id,
    ])) {
      await clearDraft(d['draft_key']);
    }
    await write(() => customStatement('DELETE FROM Takes WHERE id=?', [id]));
    return {'item': item, 'attrs': attrs};
  });
  Future<void> undo(Data previous) => write(() async {
    final t = Map<String, dynamic>.from(previous['item']);
    if ((await rows('SELECT id FROM Takes WHERE day_id=? AND position=?', [
      t['day_id'],
      t['position'].toString(),
    ])).isNotEmpty) {
      t['position'] = (await rows(
        'SELECT max(position)+1 n FROM Takes WHERE day_id=?',
        [t['day_id']],
      )).single['n'];
    }
    await insertValues('Takes', t.values.toList());
    for (final a in previous['attrs']) {
      await insertValues('Attributes', (a as Data).values.toList());
    }
  });
  Future<void> insertValues(String table, List<Object?> v) {
    if (!tables.contains(table)) throw ArgumentError();
    return customStatement(
      'INSERT INTO ' +
          table +
          ' VALUES(' +
          List.filled(v.length, '?').join(',') +
          ')',
      v,
    );
  }

  Future<void> samples() => transaction(() async {
    for (final movie in ['FRAGMENTS', 'ONE MINUTE']) {
      await project('', [movie, 'Crescent Films', 'Arjun Rao', 'Ravi Kumar']);
      final p = (await projects()).first['id'] as String;
      await customStatement('UPDATE Projects SET sample=1 WHERE id=?', [p]);
      for (int offset = 1; offset >= 0; offset--) {
        final date = today(
          (await prefs())['day_start'],
          DateTime.now().subtract(Duration(days: offset)),
        );
        await day(p, date, 'Kiran', offset == 0 ? 'Hyderabad' : 'Vizag');
        final d = (await days(p)).first['id'] as String;
        for (
          int i = 0;
          i <
              (offset == 1
                  ? 2
                  : movie == 'FRAGMENTS'
                  ? 3
                  : 5);
          i++
        ) {
          await take(p, d, {
            'scene_number': movie == 'FRAGMENTS' ? '03' : '08',
            'take_number': '0' + (i % 3 + 1).toString(),
            'camera': 'A',
            'card_number': 'A001',
            'clip_number': 'C00' + (i + 1).toString(),
            'shot': i < 3 ? 'Master' : 'Reaction',
            'description': movie == 'FRAGMENTS'
                ? 'Aadvik answers the phone'
                : i < 3
                ? 'Ria enters the corridor'
                : 'Rishi reacts to Ria',
            'comments': ['Soft focus', '', '', 'Check sound', ''][i],
          });
        }
      }
    }
  });
}
