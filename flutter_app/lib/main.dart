import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:file_picker/file_picker.dart';
import 'store.dart';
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
const green = Color(0xff00795b);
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
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: green, primary: green),
          scaffoldBackgroundColor: const Color(0xfff3f6f5),
          inputDecorationTheme: const InputDecorationTheme(
            border: OutlineInputBorder(),
            filled: true,
            fillColor: Colors.white,
          ),
        ),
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
      'project_id': widget.project?['id'],
      'day_id': widget.day?['id'],
      'shooting_date': DateTime.now().toString().substring(0, 10),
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
  }

  @override
  Widget build(BuildContext context) {
    final key = (
      level,
      (widget.day?['id'] ?? widget.project?['id'] ?? '').toString(),
    );
    final state = ref.watch(records(key));
    final list = state.asData?.value ?? <Data>[];
    final done = list.where(complete).length;
    final filtered = list
        .where(
          (r) =>
              (status == 'All' || complete(r) == (status == 'Completed')) &&
              r.values.join(' ').toLowerCase().contains(query),
        )
        .toList();
    final shown = newest ? filtered : filtered.reversed.toList();
    final take = level == 'take';
    final label = take
        ? 'New Take'
        : level == 'day'
        ? 'Shooting Day'
        : 'New Project';
    return Scaffold(
      appBar: AppBar(
        title: Text(heading),
        actions: [
          if (level != 'day')
            PopupMenuButton<String>(
              enabled: !busy,
              onSelected: (v) => run(() => transfer(v, shown)),
              itemBuilder: (_) => [
                for (final f
                    in take ? ['pdf', 'xlsx', 'csv'] : ['db', 'restore'])
                  PopupMenuItem(
                    value: f,
                    child: Text(
                      f == 'db'
                          ? 'Back up projects (.db)'
                          : f == 'restore'
                          ? 'Restore backup'
                          : 'Export ' + f.toUpperCase(),
                    ),
                  ),
              ],
            ),
        ],
      ),
      floatingActionButton: state.hasValue && !busy
          ? FloatingActionButton.extended(
              onPressed: () => edit(list),
              icon: const Icon(Icons.add),
              label: Text(label),
            )
          : null,
      body: state.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const Center(child: Text('Unable to read projects')),
        data: (_) => ListView(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 108),
          children: [
            if (busy) const LinearProgressIndicator(),
            if (level == 'project')
              const Text(
                'From Action to Edit',
                style: TextStyle(color: green, fontWeight: FontWeight.bold),
              ),
            if (take) ...[
              Text(
                '$done of ${list.length} completed',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(
                value: list.isEmpty ? 0 : done / list.length,
                color: green,
              ),
              Wrap(
                spacing: 6,
                children: [
                  for (final s in ['All', 'Pending', 'Completed'])
                    ChoiceChip(
                      label: Text(s),
                      selected: status == s,
                      onSelected: (_) => setState(() => status = s),
                    ),
                ],
              ),
            ],
            Row(
              children: [
                Expanded(
                  child: TextField(
                    onChanged: (v) => setState(() => query = v.toLowerCase()),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search',
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Reverse order',
                  onPressed: () => setState(() => newest = !newest),
                  icon: const Icon(Icons.swap_vert),
                ),
              ],
            ),
            if (shown.isEmpty)
              Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  list.isEmpty ? 'Tap + to get started' : 'No matches',
                ),
              ),
            for (final t in shown)
              Card(
                color: Colors.white,
                child: take
                    ? InkWell(
                        onTap: () => edit(list, t),
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                "Scene ${t['scene_number']}    Take ${t['take_number']}",
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      [
                                        'Cam ' + t['camera'],
                                        'Card ' + dash(t['card_number']),
                                        'Clip ' + dash(t['clip_number']),
                                      ].join('   '),
                                    ),
                                  ),
                                  Text(
                                    complete(t) ? '✓ Completed' : '◷ Pending',
                                    style: TextStyle(
                                      color: complete(t)
                                          ? green
                                          : Colors.orange.shade900,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              const Divider(),
                              Text(
                                [t['shot'], t['description'], t['comments']]
                                    .where((s) => s != null && s != '')
                                    .join(' · '),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListTile(
                        title: Text(t['name'] ?? t['shooting_date']),
                        subtitle: Text(
                          level == 'project'
                              ? (t['archived'] == 1
                                    ? 'Archived'
                                    : t['production'] ?? '')
                              : t['location'] ?? '',
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.edit_outlined),
                          onPressed: () => edit(list, t),
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => level == 'project'
                                ? LogPage(project: t)
                                : LogPage(project: widget.project, day: t),
                          ),
                        ),
                      ),
              ),
          ],
        ),
      ),
    );
  }

  String dash(String s) => s.isEmpty ? '—' : s;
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
      'comments': 'Comments',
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

  @override
  Widget build(BuildContext context) {
    final take = widget.level == 'take';
    return Scaffold(
      appBar: AppBar(
        title: Text(
          (widget.editing ? 'Edit ' : 'New ') +
              (take
                  ? 'Take'
                  : widget.level == 'day'
                  ? 'Shooting Day'
                  : 'Project'),
        ),
      ),
      body: Form(
        key: form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            for (final k in labels.keys) ...[
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: TextFormField(
                  controller: fields[k],
                  decoration: InputDecoration(labelText: labels[k]),
                  onChanged: (_) => setState(() {}),
                  maxLines: ['description', 'comments'].contains(k) ? 3 : 1,
                  readOnly: k == 'shooting_date',
                  onTap: k != 'shooting_date' || widget.editing
                      ? null
                      : () async {
                          final date = await showDatePicker(
                            context: context,
                            initialDate: DateTime.parse(fields[k]!.text),
                            firstDate: DateTime(1900),
                            lastDate: DateTime(2200),
                          );
                          if (date != null && mounted)
                            fields[k]!.text = date.toString().substring(0, 10);
                        },
                  validator: (s) =>
                      [
                            'name',
                            'prepared_by',
                            'location',
                            'scene_number',
                            'take_number',
                            'camera',
                          ].contains(k) &&
                          s!.trim().isEmpty
                      ? 'Required'
                      : null,
                ),
              ),
              if (k == 'clip_number') ...[
                TextButton(
                  onPressed: () => setState(() {
                    fields['card_number']!.clear();
                    fields['clip_number']!.clear();
                  }),
                  child: const Text('Plan take · Clear Card and Clip'),
                ),
                ListTile(
                  title: const Text('Shot type'),
                  subtitle: Text(shot),
                  trailing: const Icon(Icons.grid_view),
                  onTap: () async {
                    final v = await showModalBottomSheet<String>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      builder: (_) => Picker(shot),
                    );
                    if (v != null && mounted) setState(() => shot = v);
                  },
                ),
                const SizedBox(height: 12),
              ],
            ],
            FilledButton(
              onPressed: busy ? null : save,
              child: Text(
                take && !complete(value) ? 'Save as Pending' : 'Save',
              ),
            ),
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
        heightFactor: .87,
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Select shot type',
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                ),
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
                  mainAxisExtent: 148,
                ),
                children: [
                  for (final i in ids)
                    Card(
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
