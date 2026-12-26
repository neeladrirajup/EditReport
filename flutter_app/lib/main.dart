import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:share_plus/share_plus.dart';
import 'package:printing/printing.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'store.dart';
import 'style.dart';
import 'reports.dart';

final database = Provider<Store>((_) => throw StateError('Missing database'));
final changes = StateProvider<int>((_) => 0);
final records = FutureProvider.family<List<Data>, (String, String)>((ref, key) {
  ref.watch(changes);
  final db = ref.watch(database);
  return switch (key.$1) {
    'project' => db.rows(
      'SELECT * FROM Projects ORDER BY archived,position DESC',
    ),
    'day' => db.rows(
      '''SELECT d.*,(SELECT l.name FROM LocationVisits v JOIN Locations l ON v.location_id=l.id WHERE v.day_id=d.id ORDER BY v.position DESC LIMIT 1) location FROM ShootingDays d WHERE project_id=? ORDER BY shooting_date DESC''',
      [key.$2],
    ),
    _ => db.takes(key.$2),
  };
});

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final dir = await getApplicationSupportDirectory();
  final db = Store(
    File(dir.path + '/finaltake.db'),
    await rootBundle.loadString('assets/schema.sql'),
  );
  runApp(
    ProviderScope(
      overrides: [database.overrideWithValue(db)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme(),
        home: const LogPage(),
      ),
    ),
  );
}

class LogPage extends ConsumerStatefulWidget {
  final Data? project, day;

  const LogPage({super.key, this.project, this.day});
  @override
  ConsumerState<LogPage> createState() => _LogPageState();
}

class _LogPageState extends ConsumerState<LogPage> with WidgetsBindingObserver {
  Store get db => ref.read(database);
  List<Data> projects = [], days = [], takes = [], visits = [], cameras = [];
  Data? project, day;
  Data prefs = {};
  bool loading = true,
      busy = false,
      archived = false,
      newest = true,
      ascendingDays = false;
  String status = 'All', query = '', dateKey = '', loadError = '';
  int tab = 2;
  Map<String, String> filters = {};
  DateTimeRange? range;
  Timer? timer;
  final search = TextEditingController();
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) run(boot);
    });
    timer = Timer.periodic(const Duration(seconds: 10), (_) => tick());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    timer?.cancel();
    search.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) tick();
  }

  void notice(String s) {
    if (mounted) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(s)));
    }
  }

  Future<void> run(Future<void> Function() task) async {
    if (!mounted || busy) return;
    setState(() => busy = true);
    try {
      await task();
    } catch (e) {
      final msg = e is FormatException
          ? e.message
          : 'Unable to finish. Check the file, permissions or local storage.';
      if (loading) {
        loadError = msg;
      } else {
        notice(msg);
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void reset() {
    search.clear();
    query = '';
    filters = {};
    range = null;
    status = 'All';
    newest = true;
  }

  void show(int page) {
    if (!mounted) return;
    setState(() {
      reset();
      tab = page;
    });
  }

  Future<void> boot() async {
    prefs = await db.prefs();
    projects = await db.projects();
    archived = projects.isNotEmpty && !projects.any((p) => p['archived'] == 0);
    dateKey = today(prefs['day_start']);
    project =
        widget.project ??
        projects
            .where(
              (p) => p['id'] == prefs['current_project'] && p['archived'] == 0,
            )
            .firstOrNull;
    day = null;
    days = [];
    takes = [];
    visits = [];
    cameras = [];
    if (project != null) {
      await open(project!, selected: widget.day);
    } else {
      show(2);
    }
    loading = false;
    loadError = '';
  }

  Future<void> refresh() async {
    projects = await db.projects();
    prefs = await db.prefs();
    if (project != null) {
      final String p = project!['id'];
      project = projects.firstWhere((r) => r['id'] == p);
      days = await db.days(p);
      day = days.firstWhere((r) => r['id'] == day!['id']);
      takes = await db.takes(day!['id']);
      cameras = await db.rows(
        'SELECT name FROM Cameras WHERE project_id=? ORDER BY position',
        [p],
      );
      visits = await db.rows(
        'SELECT v.*,l.name FROM LocationVisits v JOIN Locations l ON v.location_id=l.id WHERE v.day_id=? ORDER BY position',
        [day!['id']],
      );
    }
    if (mounted) setState(() {});
  }

  Future<void> open(Data p, {Data? selected}) async {
    final chosen = selected ?? await db.ensure(p['id']);
    await db.setting('current_project', p['id']);
    archived = false;
    project = p;
    day = chosen;
    await refresh();
    show(0);
  }

  Future<void> samples() async {
    await db.samples();
    await open((await db.projects()).first);
  }

  void tick() {
    if (!mounted ||
        busy ||
        loading ||
        project == null ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        ModalRoute.of(context)?.isCurrent != true)
      return;
    final now = DateTime.now(), nextDay = today(prefs['day_start']);
    if (nextDay != dateKey) {
      run(() async {
        final prev = dateKey;
        final d = await db.ensure(project!['id']);
        if (day!['shooting_date'] == prev) {
          day = d;
          reset();
        }
        await refresh();
        dateKey = nextDay;
        notice('New shooting day available');
      });
      return;
    }
    if (reminderDue(prefs, now)) {
      run(() async {
        await db.setting('reminded_date', ymd(ist()));
        prefs = await db.prefs();
        if (await confirm(
          'Daily backup reminder',
          'Keep a copy of your projects outside this device.',
          'Back up all projects',
        ))
          await transfer('db', []);
      });
    }
  }

  Future<bool> confirm(String title, String body, String action) async {
    if (!mounted) return false;
    return await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: Text(title),
            content: Text(body),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: Text(action),
              ),
            ],
          ),
        ) ??
        false;
  }

  Future<void> transfer(String format, List<Data> unused) async {
    final temp = await Directory.systemTemp.createTemp('finaltake');
    try {
      final f = File(temp.path + '/snapshot.db');
      if (format == 'restore') {
        final selection = await FilePicker.platform.pickFiles(withData: true);
        if (selection == null || !mounted) return;
        final bytes = selection.files.single.bytes;
        if (bytes == null || bytes.isEmpty)
          throw const FormatException('Cannot read backup.');
        final native =
            ascii.decode(bytes.take(15).toList(), allowInvalid: true) ==
            'SQLite format 3';
        if (native) await f.writeAsBytes(bytes);
        if (!mounted) return;
        final restore = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Replace all projects?'),
            content: Text(
              'Restore ' +
                  selection.files.single.name +
                  '? This replaces this app’s projects. Keep a separate backup first.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Cancel'),
              ),
              TextButton(
                onPressed: () async {
                  try {
                    await transfer('db', []);
                  } catch (_) {
                    notice('Backup failed. Cancel and try again.');
                  }
                },
                child: const Text('Download current backup'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Replace and restore'),
              ),
            ],
          ),
        );
        if (restore != true) return;
        try {
          if (native) {
            await db.restore(f.path);
          } else {
            await db.legacy(utf8.decode(bytes));
          }
        } catch (_) {
          throw const FormatException(
            'Invalid backup or restore failed. Projects unchanged.',
          );
        }
        await boot();
        notice('Backup restored');
        return;
      }
      await db.backup(f.path);
      final path = await FilePicker.platform.saveFile(
        fileName: 'FinalTake-' + ymd(ist()) + '.db',
        bytes: await f.readAsBytes(),
      );
      if (path != null) {
        await db.backedUp();
        prefs = await db.prefs();
        notice('SQLite backup saved');
      }
    } finally {
      await temp.delete(recursive: true);
    }
  }

  Future<Data?> editor(String level, Data seed, bool editing) async {
    if (!mounted) return null;
    return Navigator.push<Data>(
      context,
      MaterialPageRoute(builder: (_) => Editor(level, seed, editing)),
    );
  }

  Future<void> projectForm([Data? p]) async {
    final result = await editor('project', p ?? {}, p != null);
    if (result == null) return;
    if (p != null) {
      await refresh();
      return;
    }
    final shooting = await editor('day', {
      'shooting_date': today(prefs['day_start']),
      'projectName': result['name'],
      'wizard': true,
    }, false);
    if (shooting == null) return;
    await db.transaction(() async {
      await db.project('', [
        for (final k in ['name', 'production', 'director', 'dop']) result[k],
      ]);
      final created = (await db.projects()).first;
      await db.daily(created['id'], shooting);
    });
    final created = (await db.projects()).first;
    await open(created, selected: (await db.days(created['id'])).first);
  }

  Future<void> daily([Data? old]) async {
    final d = await editor('day', {
      'project_id': project!['id'],
      'shooting_date': today(prefs['day_start']),
      'projectName': project!['name'],
      ...?old,
    }, old != null);
    if (d != null) {
      final ds = await db.days(project!['id']);
      day = ds.firstWhere((r) => r['shooting_date'] == d['shooting_date']);
      await refresh();
      show(0);
    }
  }

  Future<void> edit(List<Data> list, [Data? original]) async {
    if (project == null) {
      await projectForm();
      return;
    }
    if ((day!['prepared_by'] ?? '') == '' || (day!['location'] ?? '') == '') {
      await daily(day);
      return;
    }
    final last = takes.firstOrNull ?? <String, dynamic>{};
    final key = draftKey(day!, original?['id']);
    final draft = (await db.rows(
      'SELECT ' +
          draftCols.replaceFirst('shot_type', 'shot_type AS shot') +
          ' FROM Drafts WHERE draft_key=?',
      [key],
    )).firstOrNull;
    final seed = <String, dynamic>{
      'projectName': project!['name'],
      'project_id': project!['id'],
      'day_id': day!['id'],
      'location': day!['location'],
      'shooting_date': day!['shooting_date'],
      'scene_number': last['scene_number'] ?? '01',
      'take_number': next(last['take_number'] ?? '00'),
      'camera': last['camera'] ?? cameras.firstOrNull?['name'] ?? 'A',
      'card_number': last['card_number'] ?? '001',
      'clip_number': next(last['clip_number'] ?? 'C000'),
      'description': last['description'],
      'shot': last['shot'] ?? 'Master',
      ...?original,
      if (draft != null)
        for (final e in draft.entries)
          if (e.value != null) e.key: e.value,
      'draft_key': key,
      'cameras': <String>{for (final c in cameras) c['name'] as String},
      'history': takes,
    };
    final result = await editor('take', seed, original != null);
    if (result == null) return;
    await refresh();
    if (!mounted) return;
    if (result['deleted'] != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Take removed'),
            action: SnackBarAction(
              label: 'Undo',
              onPressed: () => run(() async {
                await db.undo(result['deleted']);
                await refresh();
              }),
            ),
          ),
        );
    } else {
      notice(
        original != null
            ? 'Take updated'
            : complete(result)
            ? 'Saved ' + result['clip_number']
            : 'Saved as pending',
      );
    }
  }

  Future<void> switchPlace() async {
    if ((day!['location'] ?? '') == '') {
      await daily(day);
      return;
    }
    final known = await db.rows(
      'SELECT name FROM Locations WHERE project_id=? AND name<>? ORDER BY name',
      [project!['id'], day!['location']],
    );
    if (!mounted) return;
    final input = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Change Location'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Now at ' +
                    day!['location'] +
                    '. Earlier takes stay at their recorded locations.',
              ),
              gap,
              if (known.isNotEmpty)
                DropdownButton<String>(
                  hint: const Text('Previously used'),
                  isExpanded: true,
                  items: [
                    for (final x in known)
                      DropdownMenuItem(
                        value: x['name'],
                        child: Text(x['name']),
                      ),
                  ],
                  onChanged: (s) => input.text = s ?? '',
                ),
              TextField(
                controller: input,
                decoration: const InputDecoration(
                  labelText: 'New Location Name',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (input.text.trim().isNotEmpty)
                Navigator.pop(c, titleCase(input.text));
            },
            child: const Text('Change Location'),
          ),
        ],
      ),
    );
    if (v == null || v == day!['location']) return;
    await db.day(project!['id'], day!['shooting_date'], day!['prepared_by'], v);
    await refresh();
  }

  Future<void> archive(Data p) async {
    final flag = p['archived'] == 0;
    if (flag && !await confirm('Archive project?', p['name'], 'Archive'))
      return;
    await db.archive(p['id'], flag);
    if (project?['id'] == p['id']) {
      project = null;
      day = null;
    }
    archived = flag;
    await refresh();
    show(2);
  }

  Future<void> chooseFilters(List<Data> list) async {
    final draft = {...filters};
    final result = await showModalBottomSheet<Map<String, String>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Filters', style: font(22)),
              gap,
              for (final item in {
                'scene_number': 'Scene',
                'camera': 'Camera',
                'shot': 'Shot type',
                'location': 'Location',
              }.entries) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: draft[item.key] ?? '',
                  decoration: InputDecoration(labelText: item.value),
                  items: [
                    for (final x in {
                      '',
                      draft[item.key] ?? '',
                      ...list.map((t) => t[item.key]?.toString() ?? ''),
                    })
                      DropdownMenuItem(
                        value: x,
                        child: Text(x.isEmpty ? 'All' : x),
                      ),
                  ],
                  onChanged: (v) => draft[item.key] = v ?? '',
                ),
                gap,
              ],
              button(
                'Apply filters',
                () => Navigator.pop(c, draft),
                primary: true,
              ),
              gap,
              button(
                'Clear filters',
                () => Navigator.pop(c, <String, String>{}),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && result != null)
      setState(() => filters = result..removeWhere((k, v) => v.isEmpty));
  }

  Widget progress(int n, int done) => panel(
    Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('$done of $n completed', style: font(14)),
            Text('${(100 * done / n).round()}%', style: font(14)),
          ],
        ),
        gap,
        LinearProgressIndicator(
          value: done / n,
          color: green,
          backgroundColor: line,
          borderRadius: BorderRadius.circular(6),
        ),
        gap,
        Row(
          children: [
            for (final s in ['All', 'Pending', 'Completed']) ...[
              if (s != 'All') const SizedBox(width: 5),
              Expanded(
                flex: s == 'All'
                    ? 7
                    : s == 'Pending'
                    ? 10
                    : 12,
                child: button(
                  '$s ${s == "All"
                      ? n
                      : s == "Pending"
                      ? n - done
                      : done}',
                  () => setState(() => status = s),
                  primary: status == s,
                  height: 40,
                ),
              ),
            ],
          ],
        ),
      ],
    ),
    pad: 12,
  );
  Widget welcome() => Scaffold(
    body: SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          14,
          MediaQuery.sizeOf(context).height * .12,
          14,
          24,
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 390),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      boxShadow: [
                        BoxShadow(
                          color: Color(0x30007658),
                          blurRadius: 28,
                          offset: Offset(0, 11),
                        ),
                      ],
                    ),
                    child: logo(115),
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  'FinalTake',
                  style: font(44, const Color(0xff00654c)),
                  textAlign: TextAlign.center,
                ),
                Text(
                  'From Action to Edit.',
                  textAlign: TextAlign.center,
                  style: font(16, muted, FontWeight.normal),
                ),
                const SizedBox(height: 56),
                button(
                  '+ Create New Project',
                  busy ? null : () => run(() => projectForm()),
                  primary: true,
                  height: 54,
                ),
                gap,
                button(
                  'Restore from Backup',
                  busy ? null : () => run(() => transfer('restore', [])),
                  soft: true,
                  height: 54,
                ),
                gap,
                TextButton(
                  onPressed: busy ? null : () => run(samples),
                  child: Text('Explore sample projects', style: font(15)),
                ),
                const SizedBox(height: 20),
                Text(
                  'No sign-in required · Stored on this device',
                  textAlign: TextAlign.center,
                  style: font(14, muted, FontWeight.normal),
                ),
                if (busy) const LinearProgressIndicator(),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> exportReport(
    Data p,
    List<Data> ds, {
    List<Data>? visible,
  }) async {
    if (ds.isEmpty) {
      notice('No shooting days');
      return;
    }
    bool results = false;
    final format = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (c) => StatefulBuilder(
        builder: (c, set) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Export report', style: font(22)),
                gap,
                Text(
                  p['name'] +
                      ' · ' +
                      (ds.length == 1
                          ? dateLabel(ds.first['shooting_date'])
                          : ds.length.toString() + ' reports'),
                ),
                if (visible != null)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(results ? 'Current results' : 'All takes'),
                    subtitle: const Text('Limit export to the current results'),
                    value: results,
                    onChanged: (v) => set(() => results = v),
                  ),
                for (final e in {
                  'pdf': 'Download PDF',
                  'print': 'Print',
                  'xlsx': 'Excel workbook',
                  'csv': 'CSV file',
                  'share': 'Share CSV',
                }.entries)
                  ListTile(
                    leading: Icon(
                      e.key == 'print'
                          ? Icons.print_outlined
                          : e.key == 'share'
                          ? Icons.share_outlined
                          : Icons.download_outlined,
                      color: green,
                    ),
                    title: Text(e.value),
                    onTap: () => Navigator.pop(c, e.key),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (format == null) return;
    final entries = <Data>[];
    for (final d in ds) {
      final ts = await db.takes(d['id']);
      final ids = visible?.map((t) => t['id']).toSet();
      for (final t in ts.reversed) {
        if (results && !ids!.contains(t['id'])) continue;
        entries.add({
          ...t,
          'project': p['name'],
          'production': p['production'],
          'director': p['director'],
          'dop': p['dop'],
          'date': d['shooting_date'],
          'by': d['prepared_by'],
        });
      }
    }
    final f = format == 'print'
        ? 'pdf'
        : format == 'share'
        ? 'csv'
        : format;
    final title =
        p['name'] +
        ' · ' +
        (ds.length == 1
            ? ds.first['shooting_date']
            : ds.length.toString() + ' shooting days');
    final filename = title.replaceAll(RegExp(r'[^\w-]+'), '_') + '.' + f;
    final bytes = f == "pdf"
        ? await printSheets(p, ds, entries, filtered: results)
        : await report(f, title, entries);
    if (format == 'print') {
      await Printing.layoutPdf(name: filename, onLayout: (_) => bytes);
      return;
    }
    if (format == 'share') {
      final box = mounted ? context.findRenderObject() as RenderBox? : null;
      await Share.shareXFiles(
        [XFile.fromData(bytes, mimeType: 'text/csv', name: filename)],
        fileNameOverrides: [filename],
        sharePositionOrigin: box == null
            ? null
            : box.localToGlobal(Offset.zero) & box.size,
      );
      return;
    }
    if (await FilePicker.platform.saveFile(fileName: filename, bytes: bytes) !=
        null)
      notice('Report saved');
  }

  Future<void> pref(String key, dynamic value) async {
    if (value == null) {
      final time = (prefs[key] ?? '20:00').toString().split(':');
      final chosen = await showTimePicker(
        context: context,
        initialTime: TimeOfDay(
          hour: int.parse(time.first),
          minute: int.parse(time.last),
        ),
      );
      if (chosen == null) return;
      value =
          chosen.hour.toString().padLeft(2, '0') +
          ':' +
          chosen.minute.toString().padLeft(2, '0');
    }
    await db.setting(key, value);
    if (key == 'day_start') {
      dateKey = today(value);
      if (project != null) day = await db.ensure(project!['id']);
    }
    await refresh();
  }

  Widget settings() {
    Widget time(String k, String label) => ListTile(
      title: Text(label),
      trailing: Text(
        clock(prefs[k] ?? '20:00') + ' IST',
        style: font(14, green),
      ),
      onTap: () => run(() => pref(k, null)),
    );
    Widget toggle(String k, String label, String hint) => SwitchListTile(
      title: Text(label),
      subtitle: Text(hint),
      value: prefs[k] == 1,
      onChanged: (v) => run(() => pref(k, v ? 1 : 0)),
    );
    final stamp = prefs['last_backup_ms'];
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        panel(
          ListTile(
            leading: const Icon(Icons.verified_user_outlined, color: green),
            title: const Text('Auto-save is on · SQLite'),
            subtitle: Text(
              prefs['saved_ms'] == null
                  ? 'Stored on this device'
                  : 'Last saved ' +
                        clock(
                          ist(
                            DateTime.fromMillisecondsSinceEpoch(
                              prefs['saved_ms'],
                            ),
                          ).toString().substring(11, 16),
                        ) +
                        ' IST',
            ),
          ),
          pad: 2,
        ),
        gap,
        Text('Shooting day', style: font(18)),
        gap,
        panel(
          Column(
            children: [
              time('day_start', 'Start time'),
              toggle(
                'carry',
                'Carry forward details',
                'Use the last location and preparer on the next day.',
              ),
            ],
          ),
          pad: 2,
        ),
        gap,
        Text('Backup & restore', style: font(18)),
        gap,
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                title: const Text('Last backup'),
                subtitle: Text(
                  stamp == null
                      ? 'No backup yet'
                      : ist(
                              DateTime.fromMillisecondsSinceEpoch(stamp),
                            ).toString().substring(0, 16) +
                            ' IST',
                ),
              ),
              button(
                'Back up all projects',
                () => run(() => transfer('db', [])),
                primary: true,
              ),
              ListTile(
                title: const Text('Restore from backup'),
                subtitle: const Text(
                  'Choose a FinalTake .db or legacy JSON backup',
                ),
                onTap: () => run(() => transfer('restore', [])),
              ),
              toggle(
                'remind',
                'Daily backup reminder',
                'While FinalTake is open',
              ),
              time('reminder_time', 'Reminder time'),
            ],
          ),
          pad: 8,
        ),
        gap,
        const Text(
          'Backups are unencrypted. Keep an independent copy outside your device.',
        ),
        gap,
        panel(
          const ListTile(
            title: Text('FinalTake'),
            subtitle: Text('From Action to Edit. · Flutter preview 17'),
          ),
          pad: 2,
        ),
      ],
    );
  }

  Widget searchRow(String hint, Widget? action) => Row(
    children: [
      Expanded(
        child: TextField(
          controller: search,
          onChanged: (v) => setState(() => query = v.trim().toLowerCase()),
          style: font(14, ink, FontWeight.normal),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search, size: 20, color: green),
            hintText: hint,
          ),
        ),
      ),
      if (action != null) ...[space, action],
    ],
  );
  bool matches(String s) =>
      query.split(RegExp(r'\s+')).every((w) => s.toLowerCase().contains(w));
  List<Data> filtered() {
    final list = takes.where(
      (r) =>
          (status == 'All' || complete(r) == (status == 'Completed')) &&
          filters.entries.every((e) => r[e.key] == e.value) &&
          matches(
            [
              for (final k in [...draftFields, 'location', 'recorded_time'])
                r[k],
            ].join(' '),
          ),
    );
    return newest ? list.toList() : list.toList().reversed.toList();
  }

  Widget log() {
    final d = day!, p = project!, shown = filtered();
    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
      children: [
        summary(p['name'], d, takes: takes, details: details),
        gap,
        if (d['shooting_date'] != dateKey) ...[
          button(
            'Previous report · Back to today',
            () => run(() => open(p)),
            soft: true,
          ),
          gap,
        ],
        if ((d['location'] ?? '') == '' || (d['prepared_by'] ?? '') == '') ...[
          button('Add daily details', () => run(() => daily(d))),
          gap,
        ],
        if (takes.isNotEmpty) ...[
          progress(takes.length, takes.where(complete).length),
          gap,
        ],
        searchRow(
          'Search scenes, clips or notes',
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              shape: rounded,
              backgroundColor: Colors.white,
              side: const BorderSide(color: line),
              minimumSize: const Size(0, 46),
              padding: const EdgeInsets.symmetric(horizontal: 10),
            ),
            onPressed: () => chooseFilters(takes),
            icon: const Icon(Icons.tune, size: 17),
            label: Text(
              filters.isEmpty
                  ? 'Filters'
                  : 'Filters (' + filters.length.toString() + ')',
            ),
          ),
        ),
        Row(
          children: [
            Expanded(
              child: Text(
                'Take Log' +
                    (shown.length == takes.length
                        ? ''
                        : ' (' + shown.length.toString() + ')'),
                style: font(18),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => newest = !newest),
              child: Row(
                children: [
                  Text(
                    newest ? 'Newest first' : 'Oldest first',
                    style: font(13, muted),
                  ),
                  Icon(
                    newest
                        ? Icons.keyboard_arrow_down
                        : Icons.keyboard_arrow_up,
                    size: 18,
                  ),
                ],
              ),
            ),
          ],
        ),
        if (shown.isEmpty)
          Text(
            takes.isEmpty
                ? 'Tap New Take to start logging.'
                : 'No matching takes',
            textAlign: TextAlign.center,
          ),
        if (visits.length > 1 &&
            newest &&
            shown.firstOrNull?['visit_id'] != visits.last['id'] &&
            shown.length == takes.length) ...[
          Text(visits.last['name'] + ' · Current', style: font(16, green)),
          const Text('No takes here yet'),
          gap,
        ],
        for (int i = 0; i < shown.length; i++) ...[
          if (visits.length > 1 &&
              (i == 0 || shown[i - 1]['visit_id'] != shown[i]['visit_id'])) ...[
            Text(visitLabel(shown[i]['visit_id']), style: font(14, green)),
            gap,
          ],
          takeCard(shown[i], () => run(() => edit(takes, shown[i]))),
          gap,
        ],
      ],
    );
  }

  String visitLabel(String id) {
    final i = visits.indexWhere((r) => r['id'] == id);
    if (i < 0) return '';
    String when(Data v) => v['arrived_ms'] == null
        ? 'Start of day'
        : clock(
            ist(
              DateTime.fromMillisecondsSinceEpoch(v['arrived_ms']),
            ).toString().substring(11, 16),
          );
    return visits[i]['name'] +
        ' · ' +
        when(visits[i]) +
        (i + 1 < visits.length ? ' – ' + when(visits[i + 1]) : ' · Last stop');
  }

  Future<void> details() async {
    if (busy || project == null || day == null) return;
    final p = project!, d = day!;
    Widget info(IconData icon,String label,String? value) => Padding(
      padding: const EdgeInsets.symmetric(vertical:6),
      child: Row(crossAxisAlignment:CrossAxisAlignment.start,children:[
        Icon(icon,color:green,size:19),space,
        SizedBox(width:98,child:Text(label,style:font(14,muted,FontWeight.normal))),
        Expanded(child:Text((value??'').isEmpty?'—':value!,style:font(15))),
      ]));
    final route = ModalBottomSheetRoute<String>(
      isScrollControlled:true, useSafeArea:true,
      barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
      backgroundColor: Colors.white,
      shape:const RoundedRectangleBorder(borderRadius:BorderRadius.vertical(top:Radius.circular(24))),
      builder:(c){
        void close([String? id]) {if(ModalRoute.of(c)?.isCurrent==true) Navigator.of(c).pop(id);}
        Widget action(String id,IconData icon,String text)=>Padding(
          padding:const EdgeInsets.only(top:8),
          child:Material(color:fog,borderRadius:BorderRadius.circular(14),clipBehavior:Clip.antiAlias,
            child:ListTile(leading:Icon(icon,color:green), title:Text(text,style:font(16)),
            trailing:const Icon(Icons.chevron_right,color:green), onTap:()=>close(id))));
        return SafeArea(top:false,child:SingleChildScrollView(padding:const EdgeInsets.fromLTRB(18,12,18,20),
          child:Column(mainAxisSize:MainAxisSize.min,crossAxisAlignment:CrossAxisAlignment.stretch,children:[
            Center(child:Container(height:4,width:40,decoration:BoxDecoration(color:line,borderRadius:BorderRadius.circular(4)))),
            Row(children:[Expanded(child:Text(p['name'],style:font(21,green))),
              IconButton(tooltip:'Close',onPressed:()=>close(),icon:const Icon(Icons.close))]),
            info(Icons.business_outlined,'Production',p['production']),
            info(Icons.chair_alt_outlined,'Director',p['director']),
            info(Icons.camera_alt_outlined,'DOP',p['dop']),
            gap,
            Container(padding:const EdgeInsets.all(14),decoration:BoxDecoration(color:mint,borderRadius:BorderRadius.circular(16)),
              child:Column(crossAxisAlignment:CrossAxisAlignment.start,children:[
                Text(dateLabel(d['shooting_date']),style:font(16,green)),
                info(Icons.person_outline,'Prepared by',d['prepared_by']),
                for(final v in visits) Padding(padding:const EdgeInsets.only(top:5),child:Row(children:[
                  const Icon(Icons.location_on_outlined,size:18,color:green),space,
                  Expanded(child:Text(visitLabel(v['id']),style:font(14,ink,FontWeight.normal)))
                ])),
              ])),
            const SizedBox(height:6),
            action('project',Icons.edit_outlined,'Edit project'),
            action('day',Icons.calendar_month_outlined,'Edit shooting day'),
            action('location',Icons.edit_location_alt_outlined,'Change Location'),
          ])));
      });
    final choice = await Navigator.of(context).push(route);
    await route.completed;
    if (!mounted || choice == null) return;
    switch(choice){
      case 'project': await run(()=>projectForm(p));
      case 'day': await run(()=>daily(d));
      case 'location': await run(switchPlace);
    }
  }

  Widget projectList() {
    final list = projects
        .where((p) => (p['archived'] == 1) == archived && matches(p['name']))
        .toList();
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        searchRow('Search projects', null),
        gap,
        Row(
          children: [
            for (final a in [false, true])
              Expanded(
                child: button(
                  (a ? 'Archived' : 'Active') +
                      ' (' +
                      projects
                          .where((p) => (p['archived'] == 1) == a)
                          .length
                          .toString() +
                      ')',
                  () => setState(() => archived = a),
                  primary: archived == a,
                ),
              ),
          ],
        ),
        gap,
        if (list.isEmpty) const Text('No matching projects'),
        for (final p in list) ...[
          panel(
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const CircleAvatar(
                    backgroundColor: mint,
                    child: Icon(Icons.folder_outlined, color: green),
                  ),
                  title: Text(p['name'], style: font(17)),
                  subtitle: Text(
                    (p['sample'] == 1 ? 'Sample · ' : '') +
                        p['days'].toString() +
                        ' days · ' +
                        p['total'].toString() +
                        ' takes',
                  ),
                  onTap: archived ? null : () => run(() => open(p)),
                  trailing: IconButton(
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => run(() => projectForm(p)),
                  ),
                ),
                Wrap(
                  children: [
                    if (!archived)
                      TextButton(
                        onPressed: () => run(() => open(p)),
                        child: const Text('Open'),
                      ),
                    TextButton(
                      onPressed: () => run(() async {
                        await exportReport(p, await db.days(p['id']));
                      }),
                      child: const Text('Export'),
                    ),
                    TextButton(
                      onPressed: () => run(() => archive(p)),
                      child: Text(archived ? 'Restore' : 'Archive'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          gap,
        ],
      ],
    );
  }

  Future<void> dates() async {
    final dates = await showDateRangePicker(
      context: context,
      initialDateRange: range,
      firstDate: DateTime(1),
      lastDate: DateTime(9999, 12, 31),
    );
    if (mounted && dates != null) setState(() => range = dates);
  }

  Widget reports() {
    final p = project!;
    final list = days.where((r) {
      final date = r['shooting_date'] as String;
      return validDate(date) &&
          matches((r['stops'] ?? '') + ' ' + date) &&
          (range == null ||
              (date.compareTo(ymd(range!.start)) >= 0 &&
                  date.compareTo(ymd(range!.end)) <= 0));
    }).toList();
    final sorted = ascendingDays ? list.reversed.toList() : list;
    return ListView(
      padding: const EdgeInsets.all(14),
      children: [
        panel(
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(p['name'], style: font(20, green)),
              Text(
                days.length.toString() +
                    ' shooting days · ' +
                    p['total'].toString() +
                    ' takes',
              ),
              gap,
              button(
                'Export all',
                () => run(() => exportReport(p, days)),
                primary: true,
              ),
            ],
          ),
        ),
        gap,
        searchRow(
          'Search locations',
          button(range == null ? 'All dates' : 'Date range', dates),
        ),
        if (range != null)
          TextButton(
            onPressed: () => setState(() => range = null),
            child: Text(
              dateLabel(ymd(range!.start)) +
                  ' – ' +
                  dateLabel(ymd(range!.end)) +
                  ' ×',
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton(
            onPressed: () => setState(() => ascendingDays = !ascendingDays),
            child: Text(ascendingDays ? 'Oldest first' : 'Newest first'),
          ),
        ),
        if (sorted.isEmpty) const Text('No reports found'),
        for (int i = 0; i < sorted.length; i++) ...[
          if (i == 0 ||
              sorted[i]['shooting_date'].substring(0, 7) !=
                  sorted[i - 1]['shooting_date'].substring(0, 7)) ...[
            Text(
              dateLabel(
                sorted[i]['shooting_date'],
              ).split(' ').skip(1).join(' '),
              style: font(17),
            ),
            gap,
          ],
          reportDay(p, sorted[i]),
          gap,
        ],
      ],
    );
  }

  Widget reportDay(Data p, Data d) => panel(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          dateLabel(d['shooting_date']) +
              (d['shooting_date'] == dateKey ? ' · Today' : ''),
          style: font(17),
        ),
        Text(d['stops'] ?? 'Location pending'),
        Text(
          [
            for (final k in ['scenes', 'total', 'cameras'])
              d[k].toString() + ' ' + (k == 'total' ? 'takes' : k),
          ].join(' · '),
        ),
        Wrap(
          children: [
            TextButton(
              onPressed: () => run(() => open(p, selected: d)),
              child: const Text('Open takes'),
            ),
            TextButton(
              onPressed: () => run(() => daily(d)),
              child: const Text('Edit'),
            ),
            TextButton(
              onPressed: () => run(() => exportReport(p, [d])),
              child: const Text('Export'),
            ),
          ],
        ),
        ExpansionTile(
          key: ValueKey(d['id']),
          tilePadding: EdgeInsets.zero,
          title: const Text('View report'),
          children: [
            Builder(
              builder: (_) => FutureBuilder<List<Data>>(
                future: db.takes(d['id']),
                builder: (_, snapshot) {
                  if (snapshot.hasError)
                    return const Text('Report unavailable');
                  if (!snapshot.hasData) return const LinearProgressIndicator();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Report Preview', style: font(18)),
                      Text(
                        [
                          p['name'],
                          p['production'],
                          p['director'],
                          p['dop'],
                          d['prepared_by'],
                        ].whereType<String>().join(' · '),
                      ),
                      gap,
                      for (final t in snapshot.data!.reversed) ...[
                        Text(t['location']),
                        takeCard(t, () => run(() => open(p, selected: d))),
                        gap,
                      ],
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ],
    ),
  );
  void navigate(int index) {
    if (index < 2 && project == null) {
      final active = projects.where((p) => p['archived'] == 0).firstOrNull;
      if (active == null) {
        notice('Create or restore a project first');
        return;
      }
      run(() async {
        await open(active);
        show(index);
      });
    } else {
      show(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading)
      return Scaffold(
        body: Center(
          child: loadError.isEmpty
              ? const CircularProgressIndicator()
              : TextButton(
                  onPressed: () => run(boot),
                  child: Text(loadError + ' Retry'),
                ),
        ),
      );
    if (projects.isEmpty && tab == 2) return welcome();
    final action = [
      '+ New Take',
      '+ Shooting Day',
      '+ Create New Project',
      '',
    ][tab];
    return Scaffold(
      appBar: bar(
        context,
        ['FinalTake', 'Reports', 'My Projects', 'Settings'][tab],
        actions: [
          if (tab == 0)
            IconButton(
              tooltip: 'Export',
              onPressed: () => run(
                () => exportReport(project!, [day!], visible: filtered()),
              ),
              icon: const Icon(Icons.ios_share),
            ),
          PopupMenuButton<String>(
            onSelected: (s) => run(() async {
              switch (s) {
                case 'location':
                  await switchPlace();
                case 'day':
                  await daily(day);
                case 'project':
                  await projectForm(project);
                case 'today':
                  await open(project!);
                case 'db':
                case 'restore':
                  await transfer(s, []);
                case 'settings':
                  show(3);
              }
            }),
            itemBuilder: (_) => [
              for (final e in {
                if (tab == 0) ...{
                  'location': 'Change Location',
                  'day': 'Edit shooting day',
                  'project': 'Edit project',
                  'today': 'Back to today',
                },
                'db': 'Back up projects',
                'restore': 'Restore from Backup',
                'settings': 'Settings',
              }.entries)
                PopupMenuItem(value: e.key, child: Text(e.value)),
            ],
          ),
        ],
      ),
      bottomNavigationBar: Material(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (tab != 3)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: const RoundedRectangleBorder(),
                    ),
                    onPressed: busy
                        ? null
                        : () => run(() async {
                            if (tab == 0) {
                              await edit(takes);
                            } else if (tab == 1) {
                              await daily();
                            } else {
                              await projectForm();
                            }
                          }),
                    child: Text(action, style: font(16, Colors.white)),
                  ),
                ),
              Row(
                children: [
                  for (int i = 0; i < 4; i++)
                    Expanded(
                      child: InkWell(
                        onTap: busy ? null : () => navigate(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Column(
                            children: [
                              Container(
                                width: 55,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: tab == i ? mint : null,
                                  borderRadius: BorderRadius.circular(24),
                                ),
                                child: Icon(
                                  [
                                    Icons.movie_outlined,
                                    Icons.description_outlined,
                                    Icons.folder_outlined,
                                    Icons.tune,
                                  ][i],
                                  color: green,
                                  size: 21,
                                ),
                              ),
                              Text(
                                ['Takes', 'Reports', 'Projects', 'Settings'][i],
                                style: font(13, tab == i ? green : muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
      body: AbsorbPointer(
        absorbing: busy,
        child: switch (tab) {
          0 => log(),
          1 => reports(),
          2 => projectList(),
          _ => settings(),
        },
      ),
    );
  }
}

const upperFields = {'name','card_number','clip_number'};
const wordFields = {'production','director','dop'};
String fieldCase(String key,String text) {
  if(upperFields.contains(key)) return text.toUpperCase();
  if(!wordFields.contains(key)) return text;
  return text.replaceAllMapped(RegExp(r"(^|[\s.'(/-])[a-z]"),(m)=>m[0]!.toUpperCase());
}
TextEditingValue formatField(String key,TextEditingValue v){
  if(!v.composing.isCollapsed) return v;
  final text = fieldCase(key,v.text);
  if(text==v.text) return v;
  int offset(int i)=> i<0 ? i : fieldCase(key,v.text.substring(0,i)).length;
  return v.copyWith(text:text,composing:TextRange.empty,selection:v.selection.copyWith(
    baseOffset:offset(v.selection.baseOffset),extentOffset:offset(v.selection.extentOffset)));
}

class Editor extends ConsumerStatefulWidget {
  final String level;
  final Data seed;
  final bool editing;
  const Editor(this.level, this.seed, this.editing, {super.key});
  @override
  ConsumerState<Editor> createState() => _EditorState();
}

class _EditorState extends ConsumerState<Editor> {
  final form = GlobalKey<FormState>();
  late final labels = switch (widget.level) {
    'project' => {
      'name': 'Project Name',
      'production': 'Production Name',
      'director': 'Director',
      'dop': 'DOP',
    },
    'day' => {
      'shooting_date': 'Shooting date',
      'prepared_by': 'Prepared by',
      'location': 'Location',
    },
    _ => {
      'scene_number': 'Scene',
      'take_number': 'Take',
      'camera': 'Camera',
      'card_number': 'Card (optional)',
      'clip_number': 'Clip (optional)',
      'description': 'Description',
      'comments': 'Comments (optional)',
    },
  };
  late final fields = {
    for (final k in labels.keys)
      k: TextEditingController(text: fieldCase(k,widget.seed[k] ?? '')),
  };
  late String shot = widget.seed['shot'] ?? 'Master';
  bool busy = false;
  Data get value => {
    ...widget.seed,
    for (final f in fields.entries) f.key: fieldCase(f.key,f.value.text.trim()),
    'shot': shot,
  };
  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> queue = Future.value();
  bool closing = false;
  void draft() {
    if (widget.level != 'take' || closing || widget.seed['draft_key'] == null)
      return;
    final snapshot = value, db = ref.read(database);
    queue = queue.then((_) => db.draft(snapshot)).catchError((Object e) {
      if (mounted)
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Draft save failed. Keep this screen open and retry.',
            ),
          ),
        );
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.level == 'take') {
      for (final f in fields.values) {
        f.addListener(draft);
      }
    }
  }

  void selectCamera(String c) {
    final known = (widget.seed['cameras'] as Set<String>?) ?? <String>{};
    final name =
        known.where((n) => n.toLowerCase() == c.toLowerCase()).firstOrNull ??
        (c.length == 1 ? c.toUpperCase() : c);
    setState(() {
      fields['camera']!.text = name;
      known.add(name);
      suggest();
    });
  }

  void suggest() {
    if (widget.editing ||
        fields['card_number']!.text.trim().isEmpty ||
        fields['clip_number']!.text.trim().isEmpty)
      return;
    final match = (widget.seed['history'] as List<Data>? ?? [])
        .where(
          (t) =>
              complete(t) &&
              t['camera'] == fields['camera']!.text &&
              t['card_number'].toLowerCase() ==
                  fields['card_number']!.text.trim().toLowerCase(),
        )
        .firstOrNull;
    fields['clip_number']!.text = match == null
        ? 'C001'
        : next(match['clip_number']).toUpperCase();
  }

  Future<void> cancel() async {
    final db = ref.read(database);
    closing = true;
    await queue;
    try {
      if (widget.level == 'take') await db.clearDraft(widget.seed['draft_key']);
      if (mounted) Navigator.pop(context);
    } catch (_) {
      closing = false;
      if (mounted)
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not clear draft')));
    }
  }

  Future<void> remove() async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Delete take?'),
        content: Text(
          'Scene ' +
              widget.seed['scene_number'] +
              ' · Take ' +
              widget.seed['take_number'],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Delete take'),
          ),
        ],
      ),
    );
    if (!mounted || yes != true) return;
    setState(() => busy = true);
    closing = true;
    final db = ref.read(database);
    try {
      await queue;
      final item = await db.removeTake(widget.seed['id']);
      if (mounted) Navigator.pop(context, <String, dynamic>{'deleted': item});
    } catch (_) {
      if (mounted) {
        closing = false;
        setState(() => busy = false);
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('Could not delete take')));
      }
    }
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() => busy = true);
    final db = ref.read(database), t = value;
    try {
      closing = true;
      await queue;
      switch (widget.level) {
        case 'project':
          if (widget.editing)
            await db.project(t['id'], [for (final k in labels.keys) t[k]]);
        case 'day':
          if (today(
                (await db.prefs())['day_start'],
              ).compareTo(t['shooting_date']) <
              0)
            throw const FormatException(
              'Choose today or a previous shooting day.',
            );
          if (t['wizard'] != true) await db.daily(t['project_id'], t);
        default:
          await db.transaction(() async {
            await db.take(t['project_id'], t['day_id'], t);
            await db.clearDraft(t['draft_key']);
          });
      }
      if (mounted) Navigator.pop(context, t);
    } catch (e) {
      if (mounted) {
        closing = false;
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e is FormatException
                  ? e.message
                  : e.toString().contains('UNIQUE')
                  ? 'Clip already logged on this camera and card'
                  : 'Save failed. Check your entries.',
            ),
          ),
        );
      }
    }
  }

  Widget field(String k, IconData icon, {bool step = false, int lines = 1}) {
    final f = fields[k]!;
    void bump(int n) {
      final match = RegExp(r'\d+(?=\D*$)').firstMatch(f.text);
      if (match == null) return;
      final x = int.parse(match[0]!) + n;
      if (x < 1) return;
      setState(() {
        f.text = f.text.replaceRange(
          match.start,
          match.end,
          x.toString().padLeft(match[0]!.length, '0'),
        );
        if (k == 'card_number') suggest();
        if (k == 'scene_number' && !widget.editing)
          fields['take_number']!.text = '01';
      });
    }

    Widget side(int n) => InkWell(
      onTap: () => bump(n),
      child: Container(
        alignment: Alignment.center,
        width: 36,
        height: 46,
        decoration: BoxDecoration(
          color: mint,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Text(n < 0 ? '−' : '+', style: font(21, green)),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        titleRow(icon, labels[k]!),
        TextFormField(
          controller: f,
          textCapitalization:upperFields.contains(k)?TextCapitalization.characters:wordFields.contains(k)?TextCapitalization.words:TextCapitalization.none,
          autocorrect:!upperFields.contains(k),
          inputFormatters:[if(upperFields.contains(k)||wordFields.contains(k)) TextInputFormatter.withFunction((_,v)=>formatField(k,v))],
          style: font(
            step ? 17 : 15,
            ink,
            step ? FontWeight.bold : FontWeight.normal,
          ),
          textAlign: step ? TextAlign.center : TextAlign.start,
          maxLines: lines,
          decoration: InputDecoration(
            contentPadding: step ? EdgeInsets.zero : null,
            prefixIcon: step ? side(-1) : null,
            suffixIcon: step ? side(1) : null,
            prefixIconConstraints: const BoxConstraints(minWidth: 32),
            suffixIconConstraints: const BoxConstraints(minWidth: 32),
            hintText: k == 'description'
                ? 'Describe the shot'
                : k == 'comments'
                ? 'Add a note for the editor'
                : null,
          ),
          readOnly: k == 'shooting_date',
          onTap: k != 'shooting_date'
              ? null
              : () async {
                  final d = await showDatePicker(
                    context: context,
                    initialDate: DateTime.parse(f.text),
                    firstDate: DateTime(1900),
                    lastDate: DateTime(2200),
                  );
                  if (d != null && mounted)
                    f.text = d.toString().substring(0, 10);
                },
          validator: (v) =>
              [
                    'name',
                    'production',
                    'director',
                    'dop',
                    'prepared_by',
                    'location',
                    'scene_number',
                    'take_number',
                    'camera',
                  ].contains(k) &&
                  v!.trim().isEmpty
              ? 'Required'
              : null,
          onChanged: (v) => setState(() {
            if (k == 'scene_number' && !widget.editing)
              fields['take_number']!.text = '01';
          }),
        ),
      ],
    );
  }

  Future<void> addCamera() async {
    String name = '';
    final result = await showDialog<String>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Add camera'),
        content: TextField(
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Camera name or ID'),
          onChanged: (v) => name = v.trim(),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () {
              if (name.isNotEmpty) Navigator.pop(c, name);
            },
            child: const Text('Use camera'),
          ),
        ],
      ),
    );
    if (mounted && result != null) selectCamera(result);
  }

  @override
  Widget build(BuildContext context) {
    final take = widget.level == 'take',
        project = widget.level == 'project',
        t = value;
    final title = take
        ? (widget.editing ? 'Edit Take' : 'New Take')
        : project
        ? (widget.editing ? 'Edit Project' : 'Create New Project')
        : 'Shooting Day';
    final cameras = <String>{
      if (take) ...?(widget.seed['cameras'] as Set<String>?),
      if (take) t['camera'] as String,
    };
    Widget pair(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        space,
        Expanded(child: b),
      ],
    );
    return Scaffold(
      appBar: bar(
        context,
        title,
        back: true,
        actions: [
          if (take && widget.editing)
            IconButton(
              tooltip: 'Delete',
              onPressed: busy ? null : remove,
              icon: const Icon(Icons.delete_outline, color: Colors.red),
            ),
        ],
      ),
      bottomNavigationBar: Material(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: pair(
              button('Cancel', busy ? null : cancel, soft: true),
              button(
                take && !complete(t)
                    ? 'Save as Pending'
                    : widget.editing
                    ? 'Save changes'
                    : take
                    ? 'Save Take'
                    : project
                    ? 'Continue'
                    : 'Save',
                busy ? null : save,
                primary: true,
              ),
            ),
          ),
        ),
      ),
      body: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 32),
          children: [
            if (!take) ...[
              if (!widget.editing) ...[
                Text(
                  project
                      ? 'Step 1 of 2 · Enter once per project'
                      : 'Daily shooting details',
                  style: font(14, muted, FontWeight.normal),
                ),
                gap,
              ],
              for (final k in labels.keys) ...[
                field(
                  k,
                  {
                        'name': Icons.folder_outlined,
                        'production': Icons.business,
                        'director': Icons.chair_alt_outlined,
                        'dop': Icons.camera_alt_outlined,
                        'location': Icons.location_on_outlined,
                        'prepared_by': Icons.person_outline,
                      }[k] ??
                      Icons.calendar_today_outlined,
                ),
                gap,
              ],
            ] else ...[
              summary(t['projectName'], t),
              gap,
              panel(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    pair(
                      field(
                        'scene_number',
                        Icons.theaters_outlined,
                        step: true,
                      ),
                      field('take_number', Icons.movie_outlined, step: true),
                    ),
                    gap,
                    titleRow(Icons.videocam_outlined, 'Camera'),
                    LayoutBuilder(
                      builder: (_, box) => Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final c in cameras)
                            SizedBox(
                              width: (box.maxWidth - 8) / 2,
                              child: button(
                                'Camera ' + c,
                                () => selectCamera(c),
                                selected: t['camera'] == c,
                              ),
                            ),
                          SizedBox(
                            width: (box.maxWidth - 8) / 2,
                            child: button('+ Add', addCamera),
                          ),
                        ],
                      ),
                    ),
                    gap,
                    pair(
                      field('card_number', Icons.sd_card_outlined),
                      field('clip_number', Icons.video_file_outlined),
                    ),
                    gap,
                    if (complete(t))
                      button(
                        'Plan take · Clear Card and Clip',
                        () => setState(() {
                          fields['card_number']!.clear();
                          fields['clip_number']!.clear();
                        }),
                      )
                    else
                      tag(
                        'Pending · Add both Card and Clip to complete this take.',
                        const Color(0xfffff1d5),
                        const Color(0xff884600),
                      ),
                    gap,
                    titleRow(Icons.filter_center_focus, 'Shot Type'),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        shape: rounded,
                        side: const BorderSide(color: Color(0xffb6cbc5)),
                        minimumSize: const Size(0, 46),
                      ),
                      onPressed: () async {
                        final v = await showModalBottomSheet<String>(
                          context: context,
                          isScrollControlled: true,
                          useSafeArea: true,
                          builder: (_) => Picker(shot),
                        );
                        if (v != null && mounted) {
                          setState(() => shot = v);
                          draft();
                        }
                      },
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              shot,
                              style: font(15, ink, FontWeight.normal),
                            ),
                          ),
                          const Icon(Icons.keyboard_arrow_down),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              gap,
              panel(
                Column(
                  children: [
                    field('description', Icons.notes, lines: 2),
                    gap,
                    field('comments', Icons.chat_bubble_outline, lines: 2),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class Picker extends StatefulWidget {
  final String current;
  const Picker(this.current, {super.key});
  @override
  State<Picker> createState() => _PickerState();
}

class _PickerState extends State<Picker> {
  String query = '';
  @override
  Widget build(BuildContext context) {
    final ids = [
      for (int i = 0; i < shots.length; i++)
        if (shots[i].toLowerCase().contains(query)) i,
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        8,
        16,
        MediaQuery.viewInsetsOf(context).bottom,
      ),
      child: FractionallySizedBox(
        heightFactor: .86,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(child: Text('Select shot type', style: font(21))),
                const CloseButton(),
              ],
            ),
            TextField(
              decoration: const InputDecoration(
                hintText: 'Search shot types',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => query = v.toLowerCase()),
            ),
            const SizedBox(height: 12),
            if (ids.isEmpty) const Text('No matching shots'),
            Expanded(
              child: GridView(
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  mainAxisExtent: 134,
                ),
                children: [
                  for (final i in ids)
                    Card(
                      color: Colors.white,
                      elevation: 0,
                      margin: EdgeInsets.zero,
                      clipBehavior: Clip.antiAlias,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(
                          color: shots[i] == widget.current
                              ? green
                              : Colors.black12,
                          width: 2,
                        ),
                      ),
                      child: InkWell(
                        onTap: () => Navigator.pop(context, shots[i]),
                        child: Stack(
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: Image.asset(
                                    'assets/$i.webp',
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                Padding(
                                  padding: const EdgeInsets.all(7),
                                  child: Text(
                                    shots[i],
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            if (shots[i] == widget.current)
                              const Positioned(
                                top: 6,
                                right: 6,
                                child: CircleAvatar(
                                  radius: 13,
                                  backgroundColor: green,
                                  child: Icon(
                                    Icons.check,
                                    size: 18,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
