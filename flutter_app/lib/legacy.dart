part of 'store.dart';

extension Legacy on Store {
  Future<void> extra(
    int slot,
    String owner,
    Data data,
    String handled, [
    int depth = 0,
  ]) async {
    if (depth > 64) throw const FormatException();
    for (final e in data.entries) {
      if (handled.split(' ').contains(e.key)) continue;
      final v = e.value, id = uid.v4();
      final kind = v == null
          ? 'null'
          : v is String
          ? 'string'
          : v is num
          ? 'number'
          : v is bool
          ? 'boolean'
          : v is List
          ? 'array'
          : 'object';
      await insertValues('Attributes', [
        id,
        for (int i = 0; i < 7; i++) i == slot ? owner : null,
        e.key,
        kind,
        v is String ? v : null,
        v is num ? v : null,
        v is bool ? (v ? 1 : 0) : null,
      ]);
      if (v is Map<String, dynamic>) await extra(6, id, v, '', depth + 1);
      if (v is List)
        await extra(
          6,
          id,
          {for (int i = 0; i < v.length; i++) i.toString(): v[i]},
          '',
          depth + 1,
        );
    }
  }

  Future<void> legacy(String raw) async {
    final data = jsonDecode(raw) as Data;
    if (data['version'] != 1 ||
        data['projects'] is! List ||
        data['drafts'] is! Map ||
        !validTime(data['start']) ||
        !validTime(data['remindAt'] ?? '20:00'))
      throw const FormatException('Invalid legacy backup');
    String requiredText(dynamic value) {
      if (value is! String || value.trim().isEmpty)
        throw const FormatException('Missing required data');
      return value;
    }

    await write(() async {
      for (final table in tables.reversed) {
        await customStatement('DELETE FROM ' + table);
      }
      final mapping = <String, (String, String)>{};
      final types = <String, String>{};
      int pi = 0;
      for (final Data p in data['projects']) {
        final pid = requiredText(p['id']);
        await insertValues('Projects', [
          pid,
          pi++,
          requiredText(p['name']),
          p['production'],
          p['director'],
          p['dop'],
          p['arch'] == true ? 1 : 0,
          p['sample'] == true ? 1 : 0,
        ]);
        await extra(
          0,
          pid,
          p,
          'id name production director dop arch sample cameras days',
        );
        final cams = <String, String>{}, places = <String, String>{};
        for (final String name in p['cameras'] ?? []) {
          cams.putIfAbsent(name, () => uid.v4());
        }
        int di = 0;
        for (final Data d in p['days']) {
          final date = requiredText(d['date']), did = uid.v4();
          if (!validDate(date))
            throw const FormatException('Invalid shooting date');
          mapping[pid + ':' + date] = (pid, did);
          await insertValues('ShootingDays', [did, pid, di++, date, d['by']]);
          await extra(1, did, d, 'date by location visits takes');
          final visits = <String>[];
          final List stops = d['visits'] ?? [];
          for (final Data v
              in stops.isEmpty
                  ? [
                      {'name': d['location'] ?? ''},
                    ]
                  : stops) {
            final String name = v['name'];
            final id = uid.v4();
            await insertValues('LocationVisits', [
              id,
              pid,
              did,
              places.putIfAbsent(name, () => uid.v4()),
              visits.length,
              v['at'],
            ]);
            await extra(2, id, v, 'name at');
            visits.add(id);
          }
          int ti = 0;
          for (final Data t in d['takes']) {
            final id = requiredText(t['id']),
                camera = requiredText(t['camera']);
            if (t['card'] is! String || t['clip'] is! String)
              throw const FormatException('Invalid card or clip');
            await insertValues('Takes', [
              id,
              pid,
              did,
              visits[t['visit'] ?? 0],
              cams.putIfAbsent(camera, () => uid.v4()),
              types.putIfAbsent(t['type'] ?? 'Master', () => uid.v4()),
              ti++,
              requiredText(t['scene']),
              requiredText(t['take']),
              t['card'],
              t['clip'],
              t['desc'],
              t['notes'],
              t['time'],
            ]);
            await extra(
              3,
              id,
              t,
              'id camera scene take card clip desc notes time type visit',
            );
          }
        }
        int ci = 0;
        for (final e in cams.entries) {
          await insertValues('Cameras', [e.value, pid, e.key, ci++]);
        }
        for (final e in places.entries) {
          await insertValues('Locations', [e.value, pid, e.key]);
        }
      }
      for (final e in types.entries) {
        await insertValues('ShotTypes', [e.value, e.key]);
      }
      for (final e in (data['drafts'] as Data).entries) {
        final id = uid.v4(),
            i = e.key.lastIndexOf(':'),
            draftData = e.value as Data;
        final ref = i < 0 ? null : mapping[e.key.substring(0, i)];
        final tk = e.key.substring(i + 1);
        final existing = await rows('SELECT id FROM Takes WHERE id=?', [tk]);
        await insertValues('Drafts', [
          id,
          e.key,
          ref?.$1,
          ref?.$2,
          existing.isEmpty ? null : tk,
          for (final k in [
            'scene',
            'take',
            'camera',
            'card',
            'clip',
            'type',
            'desc',
            'notes',
          ])
            draftData[k],
        ]);
        await extra(
          4,
          id,
          draftData,
          'scene take camera card clip type desc notes',
        );
      }
      await insertValues('Settings', [
        'app',
        data['current'] == '' ? null : data['current'],
        data['start'],
        data['carry'] == false ? 0 : 1,
        data['remind'] == true ? 1 : 0,
        data['remindAt'],
        data['reminded'],
        data['saved'],
        data['lastBackup'],
        1,
      ]);
      await extra(
        5,
        'app',
        data,
        'projects version drafts current start carry remind remindAt reminded saved lastBackup',
      );
      if ((await rows('PRAGMA foreign_key_check')).isNotEmpty)
        throw const FormatException('Broken relationships');
      await customStatement(
        "INSERT INTO BackupHistory(event_ms,event) VALUES(?,'migration')",
        [DateTime.now().millisecondsSinceEpoch],
      );
    });
  }
}
