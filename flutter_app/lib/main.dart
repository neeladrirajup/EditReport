import 'dart:io';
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
  final bool startDay;
  const LogPage({super.key, this.startDay = false, this.project, this.day});
  @override
  ConsumerState<LogPage> createState() => _LogPageState();
}

class _LogPageState extends ConsumerState<LogPage> {
  String status = 'All', query = '';
  bool newest = true, busy = false;
  String get level => widget.project == null
      ? 'project'
      : widget.day == null
      ? 'day'
      : 'take';
  Store get db => ref.read(database);
  void notice(String s) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s)));
  }

  Future<void> run(Future<void> Function() task) async {
    if (busy) return;
    setState(() => busy = true);
    try {
      await task();
      if (mounted) ref.read(changes.notifier).state++;
    } catch (e) {
      notice(
        e.toString().contains('UNIQUE')
            ? 'Already logged. Check the camera, card and clip.'
            : 'Unable to complete this action. Check the file or fields.',
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> transfer(String format, List<Data> list) async {
    final temp = await Directory.systemTemp.createTemp('finaltake');
    final file = File(temp.path + '/copy.db');
    try {
      if (format == 'restore') {
        final selection = await FilePicker.platform.pickFiles(withData: true);
        if (selection == null || !mounted) return;
        await file.writeAsBytes(selection.files.single.bytes!);
        if (!mounted) return;
        final yes = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Replace all Flutter projects?'),
            content: const Text(
              'Keep a backup first. Choose a FinalTake SQLite v4 database.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(c, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Restore'),
              ),
            ],
          ),
        );
        if (yes == true) {
          await db.restore(file.path);
          if (mounted) {
            setState(() => tab = 0);
            Navigator.popUntil(context, (r) => r.isFirst);
          }
          notice('Projects restored');
        }
        return;
      }
      if (format == 'db') await db.backup(file.path);
      final bytes = format == 'db'
          ? await file.readAsBytes()
          : await report(format, heading, list);
      final path = await FilePicker.platform.saveFile(
        fileName:
            'FinalTake-' +
            DateTime.now().millisecondsSinceEpoch.toString() +
            '.' +
            format,
        bytes: bytes,
      );
      if (path != null) notice('File saved');
    } finally {
      await temp.delete(recursive: true);
    }
  }

  String get heading => [
    widget.project?['name'] ?? 'FinalTake',
    if (widget.day != null) widget.day!['shooting_date'],
  ].join(' · ');
  Future<void> edit(List<Data> list, [Data? original]) async {
    final t = original ?? <String, dynamic>{};
    final last = list.firstOrNull ?? <String, dynamic>{};
    final seed = <String, dynamic>{
      'projectName': widget.project?['name'],
      'cameras': <String>{
        if (level == 'take')
          for (final item in list) item['camera'] as String,
      },
      'location': widget.day?['location'],
      'description': level == 'take' ? last['description'] : null,
      'project_id': widget.project?['id'],
      'day_id': widget.day?['id'],
      'shooting_date':
          widget.day?['shooting_date'] ??
          DateTime.now().toString().substring(0, 10),
      'scene_number': last['scene_number'] ?? '01',
      'take_number': next(last['take_number'] ?? '00'),
      'camera': last['camera'] ?? 'A',
      'card_number': last['card_number'] ?? '001',
      'clip_number': next(last['clip_number'] ?? 'C000'),
      'shot': last['shot'] ?? 'Master',
      ...t,
    };
    final result = await Navigator.push<Data>(
      context,
      MaterialPageRoute(builder: (_) => Editor(level, seed, original != null)),
    );
    if (result == null || !mounted) return;
    ref.read(changes.notifier).state++;
    if (original == null && level == 'project') {
      final p = (await db.rows(
        'SELECT * FROM Projects ORDER BY position DESC LIMIT 1',
      )).first;
      if (!mounted) return;
      setState(() => showWelcome = false);
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => LogPage(project: p, startDay: true)),
      );
    } else if (level == 'day' && original == null) {
      final days = await db.rows(
        'SELECT * FROM ShootingDays WHERE project_id=? AND shooting_date=?',
        [widget.project!['id'], result['shooting_date']],
      );
      if (mounted)
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => LogPage(
              project: widget.project,
              day: {...days.first, 'location': result['location']},
            ),
          ),
        );
    }
  }

  @override
  void initState() {
    super.initState();
    if (widget.startDay)
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) edit([]);
      });
  }

  bool archived = false, showWelcome = true;
  int tab = 0;
  Map<String, String> filters = {};
  Future<void> open(Data project) async {
    final days = await db.rows(
      '''SELECT d.*,(SELECT l.name FROM LocationVisits v JOIN Locations l ON v.location_id=l.id WHERE v.day_id=d.id ORDER BY v.position DESC LIMIT 1) location FROM ShootingDays d WHERE project_id=? ORDER BY shooting_date DESC''',
      [project['id']],
    );
    if (!mounted) return;
    setState(() => showWelcome = false);
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => LogPage(project: project, day: days.firstOrNull),
      ),
    );
  }

  Future<void> samples() async {
    await db.transaction(() async {
      for (final name in ['FRAGMENTS', 'ONE MINUTE']) {
        await db.project('', [
          name,
          'Crescent Films',
          'Arjun Rao',
          'Ravi Kumar',
        ]);
        final p = (await db.rows(
          'SELECT * FROM Projects ORDER BY position DESC LIMIT 1',
        )).first;
        await db.customStatement('UPDATE Projects SET sample=1 WHERE id=?', [
          p['id'],
        ]);
        final date = DateTime.now().toString().substring(0, 10);
        await db.day(p['id'], date, 'Kiran', 'Hyderabad');
        final d = (await db.rows(
          'SELECT id FROM ShootingDays WHERE project_id=?',
          [p['id']],
        )).single['id'];
        for (int i = 0; i < (name == 'FRAGMENTS' ? 3 : 5); i++) {
          await db.take(p['id'], d, {
            'scene_number': name == 'FRAGMENTS' ? '03' : '08',
            'take_number': '0${i % 3 + 1}',
            'camera': 'A',
            'card_number': 'A001',
            'clip_number': 'C00${i + 1}',
            'shot': i < 3 ? 'Master' : 'Reaction',
            'description': name == 'FRAGMENTS'
                ? 'Aadvik answers the phone'
                : i < 3
                ? 'Ria enters the corridor'
                : 'Rishi reacts to Ria',
            'comments': ['Soft focus', '', '', 'Check sound', ''][i],
          });
        }
      }
    });
    final p = (await db.rows(
      'SELECT * FROM Projects ORDER BY position DESC LIMIT 1',
    )).first;
    if (mounted) {
      ref.read(changes.notifier).state++;
      await open(p);
    }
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
                  busy ? null : () => edit([]),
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
  @override
  Widget build(BuildContext context) {
    final take = level == 'take',
        projects = level == 'project',
        project = widget.project;
    final state = ref.watch(
      records((level, (widget.day?['id'] ?? project?['id'] ?? '').toString())),
    );
    final list = state.asData?.value ?? <Data>[];
    if (projects && showWelcome && state.hasValue && list.isEmpty)
      return welcome();
    final done = list.where(complete).length;
    final filtered = list
        .where(
          (r) =>
              (!projects || archived == (r['archived'] == 1)) &&
              (status == 'All' || complete(r) == (status == 'Completed')) &&
              filters.entries.every((e) => r[e.key] == e.value) &&
              r.values.join(' ').toLowerCase().contains(query),
        )
        .toList();
    final shown = newest ? filtered : filtered.reversed.toList();
    void export() => showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final f in ['pdf', 'xlsx', 'csv'])
              ListTile(
                leading: const Icon(Icons.ios_share),
                title: Text('Export ' + f.toUpperCase()),
                onTap: () {
                  Navigator.pop(c);
                  run(() => transfer(f, shown));
                },
              ),
          ],
        ),
      ),
    );
    void reports() => Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => LogPage(project: project)),
    );
    final settings = tab == 3;
    final title = settings
        ? 'Settings'
        : projects
        ? 'My Projects'
        : take
        ? 'FinalTake'
        : 'Reports';
    final action = take
        ? '+ New Take'
        : projects
        ? '+ Create New Project'
        : '+ Shooting Day';
    return Scaffold(
      appBar: bar(
        context,
        title,
        back: !take && !projects,
        actions: [
          if (take && !settings)
            IconButton(
              tooltip: 'Export',
              onPressed: export,
              icon: const Icon(Icons.ios_share),
            ),
          if (!settings)
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'settings') {
                  setState(() => tab = 3);
                } else if (v == 'reports') {
                  reports();
                } else if (v == 'projects') {
                  Navigator.popUntil(context, (r) => r.isFirst);
                } else {
                  run(() => transfer(v, []));
                }
              },
              itemBuilder: (_) => [
                if (take)
                  const PopupMenuItem(
                    value: 'reports',
                    child: Text('Shooting days'),
                  ),
                if (!projects)
                  const PopupMenuItem(
                    value: 'projects',
                    child: Text('My Projects'),
                  ),
                const PopupMenuItem(
                  value: 'db',
                  child: Text('Back up projects'),
                ),
                if (projects)
                  const PopupMenuItem(
                    value: 'restore',
                    child: Text('Restore from Backup'),
                  ),
                const PopupMenuItem(value: 'settings', child: Text('Settings')),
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
              if (!settings)
                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: const RoundedRectangleBorder(),
                    ),
                    onPressed: busy || !state.hasValue
                        ? null
                        : () => edit(list),
                    child: Text(action, style: font(16, Colors.white)),
                  ),
                ),
              Row(
                children: [
                  for (int i = 0; i < 4; i++)
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          if (!projects && !take && i != 3) {
                            setState(() => tab = 0);
                            if (i == 2) {
                              Navigator.popUntil(context, (r) => r.isFirst);
                            }
                            if (i == 0 && list.isNotEmpty) {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LogPage(
                                    project: project,
                                    day: list.first,
                                  ),
                                ),
                              );
                            }
                            return;
                          }
                          if (i == 3) {
                            setState(() => tab = 3);
                            return;
                          }
                          setState(() => tab = 0);
                          if (i == 2) {
                            if (take)
                              Navigator.popUntil(context, (r) => r.isFirst);
                            return;
                          }
                          if (projects) {
                            final p = list
                                .where((x) => x['archived'] == 0)
                                .firstOrNull;
                            if (p == null) {
                              notice('Open an active project first');
                              return;
                            }
                            if (i == 0) {
                              open(p);
                            } else {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LogPage(project: p),
                                ),
                              );
                            }
                          } else if (i == 1) {
                            reports();
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          child: Column(
                            children: [
                              Container(
                                width: 55,
                                height: 30,
                                decoration: BoxDecoration(
                                  color:
                                      i ==
                                          (settings
                                              ? 3
                                              : projects
                                              ? 2
                                              : take
                                              ? 0
                                              : 1)
                                      ? mint
                                      : null,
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
                                style: font(
                                  13,
                                  i ==
                                          (settings
                                              ? 3
                                              : projects
                                              ? 2
                                              : take
                                              ? 0
                                              : 1)
                                      ? green
                                      : muted,
                                ),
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
      body: settings
          ? ListView(
              padding: const EdgeInsets.all(14),
              children: [
                panel(
                  Column(
                    children: [
                      ListTile(
                        leading: const Icon(Icons.storage, color: green),
                        title: Text('Local storage', style: font(16)),
                        subtitle: const Text(
                          'Relational SQLite · Stored on this device',
                        ),
                      ),
                      ListTile(
                        leading: const Icon(
                          Icons.backup_outlined,
                          color: green,
                        ),
                        title: const Text('Back up projects'),
                        onTap: () => run(() => transfer('db', [])),
                      ),
                      ListTile(
                        leading: const Icon(Icons.restore, color: green),
                        title: const Text('Restore from Backup'),
                        onTap: () {
                          run(() => transfer('restore', []));
                        },
                      ),
                    ],
                  ),
                ),
                gap,
                button('Back', () => setState(() => tab = 0)),
              ],
            )
          : state.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) =>
                  const Center(child: Text('Unable to read projects')),
              data: (_) => ListView(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 24),
                children: [
                  if (busy) const LinearProgressIndicator(),
                  if (take) ...[
                    summary(
                      project!['name'],
                      widget.day!,
                      takes: list,
                      details: reports,
                    ),
                    gap,
                    if (list.isNotEmpty) ...[progress(list.length, done), gap],
                  ],
                  if (!take && !projects) ...[
                    Text(project!['name'], style: font(21, green)),
                    gap,
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          style: font(14, ink, FontWeight.normal),
                          onChanged: (v) =>
                              setState(() => query = v.toLowerCase()),
                          decoration: InputDecoration(
                            prefixIcon: const Icon(
                              Icons.search,
                              size: 20,
                              color: green,
                            ),
                            hintText: projects
                                ? 'Search projects'
                                : take
                                ? 'Search scenes, clips or notes'
                                : 'Search reports',
                          ),
                        ),
                      ),
                      if (take) ...[
                        space,
                        OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            shape: rounded,
                            backgroundColor: Colors.white,
                            side: const BorderSide(color: line),
                            minimumSize: const Size(0, 46),
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                          ),
                          onPressed: () => chooseFilters(list),
                          icon: const Icon(Icons.tune, size: 17),
                          label: Text(
                            filters.isEmpty
                                ? 'Filters'
                                : 'Filters (${filters.length})',
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (projects) ...[
                    gap,
                    Row(
                      children: [
                        for (final a in [false, true])
                          Expanded(
                            child: button(
                              (a ? 'Archived' : 'Active') +
                                  ' (${list.where((r) => (r["archived"] == 1) == a).length})',
                              () => setState(() => archived = a),
                              primary: archived == a,
                            ),
                          ),
                      ],
                    ),
                  ],
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          take
                              ? 'Take Log'
                              : projects
                              ? 'Projects'
                              : 'Shooting days',
                          style: font(18),
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() => newest = !newest),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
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
                      list.isEmpty ? 'Tap + to get started' : 'No matches',
                      textAlign: TextAlign.center,
                    ),
                  for (final t in shown) ...[
                    if (take)
                      takeCard(t, () => edit(list, t))
                    else
                      panel(
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: CircleAvatar(
                            backgroundColor: mint,
                            child: Icon(
                              projects
                                  ? Icons.folder_outlined
                                  : Icons.calendar_today,
                              color: green,
                            ),
                          ),
                          title: Text(
                            projects
                                ? t['name']
                                : dateLabel(t['shooting_date']),
                            style: font(17),
                          ),
                          subtitle: Text(
                            (projects ? t['production'] : t['location']) ?? '',
                          ),
                          trailing: IconButton(
                            icon: const Icon(Icons.edit_outlined),
                            onPressed: () => edit(list, t),
                          ),
                          onTap: () {
                            if (projects) {
                              open(t);
                            } else {
                              Navigator.pushReplacement(
                                context,
                                MaterialPageRoute(
                                  builder: (_) =>
                                      LogPage(project: project, day: t),
                                ),
                              );
                            }
                          },
                        ),
                        pad: 10,
                      ),
                    gap,
                  ],
                ],
              ),
            ),
    );
  }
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
      k: TextEditingController(text: widget.seed[k] ?? ''),
  };
  late String shot = widget.seed['shot'] ?? 'Master';
  bool busy = false;
  Data get value => {
    ...widget.seed,
    for (final f in fields.entries) f.key: f.value.text.trim(),
    'shot': shot,
  };
  @override
  void dispose() {
    for (final f in fields.values) {
      f.dispose();
    }
    super.dispose();
  }

  Future<void> save() async {
    if (busy || !form.currentState!.validate()) return;
    setState(() => busy = true);
    final db = ref.read(database), t = value;
    try {
      switch (widget.level) {
        case 'project':
          await db.project(t['id'] ?? '', [for (final k in labels.keys) t[k]]);
        case 'day':
          await db.day(
            t['project_id'],
            t['shooting_date'],
            t['prepared_by'],
            t['location'],
          );
        default:
          await db.take(t['project_id'], t['day_id'], t);
      }
      if (mounted) Navigator.pop(context, t);
    } catch (e) {
      if (mounted) {
        setState(() => busy = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.toString().contains('UNIQUE')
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
          onTap: k != 'shooting_date' || widget.editing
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
    if (mounted && result != null)
      setState(() => fields['camera']!.text = result);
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
      ...?widget.seed['cameras'] as Set<String>?,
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
      appBar: bar(context, title, back: true),
      bottomNavigationBar: Material(
        color: Colors.white,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: pair(
              button(
                'Cancel',
                busy ? null : () => Navigator.pop(context),
                soft: true,
              ),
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
                                () =>
                                    setState(() => fields['camera']!.text = c),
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
                        if (v != null && mounted) setState(() => shot = v);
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
