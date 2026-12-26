import 'package:flutter/material.dart';
import 'store.dart';

const green = Color(0xff00795b),
    ink = Color(0xff142e35),
    mint = Color(0xffe1f5ed),
    line = Color(0xffdbe6e5),
    muted = Color(0xff516866),
    fog = Color(0xfff3f6f7);
const gap = SizedBox(height: 12), space = SizedBox(width: 10);
TextStyle font(double size, [Color c = ink, FontWeight w = FontWeight.bold]) =>
    TextStyle(fontFamily: "Roboto", fontSize: size, color: c, fontWeight: w);
final rounded = RoundedRectangleBorder(borderRadius: BorderRadius.circular(14));
ThemeData theme() {
  final border = OutlineInputBorder(
    borderRadius: BorderRadius.circular(13),
    borderSide: const BorderSide(color: Color(0xffb6cbc5)),
  );
  return ThemeData(
    useMaterial3: true,
    fontFamily: "Roboto",
    scaffoldBackgroundColor: fog,
    colorScheme: ColorScheme.fromSeed(
      seedColor: green,
      primary: green,
      surface: Colors.white,
      onSurface: ink,
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: fog,
      scrolledUnderElevation: 0,
      foregroundColor: green,
      centerTitle: false,
      toolbarHeight: 66,
      titleSpacing: 4,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: Colors.white,
      isDense: true,
      contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
      border: border,
      enabledBorder: border,
      focusedBorder: border.copyWith(
        borderSide: const BorderSide(color: green, width: 2),
      ),
    ),
    bottomSheetTheme: const BottomSheetThemeData(backgroundColor: Colors.white),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: rounded,
        textStyle: font(15),
        minimumSize: const Size(0, 48),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(textStyle: font(14)),
    ),
  );
}

String dateLabel(String s) {
  final d = DateTime.tryParse(s);
  if (d == null) return s;
  return '${d.day} ${"Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec".split(" ")[d.month - 1]} ${d.year}';
}

Widget logo(double n) => ClipOval(
  child: Image.asset('assets/logo.png', width: n, height: n),
);
Widget panel(Widget child, {double pad = 14, Color? edge}) => Container(
  width: double.infinity,
  padding: EdgeInsets.all(pad),
  decoration: BoxDecoration(
    color: Colors.white,
    borderRadius: BorderRadius.circular(15),
    border: Border.all(color: line),
    boxShadow: const [
      BoxShadow(color: Color(0x06103939), blurRadius: 6, offset: Offset(0, 2)),
    ],
  ),
  foregroundDecoration: edge == null
      ? null
      : BoxDecoration(
          borderRadius: BorderRadius.circular(15),
          border: Border(left: BorderSide(color: edge, width: 4)),
        ),
  child: child,
);
Widget button(
  String text,
  VoidCallback? action, {
  bool primary = false,
  bool soft = false,
  bool selected = false,
  double height = 46,
}) => SizedBox(
  height: height,
  child: FilledButton(
    style: FilledButton.styleFrom(
      backgroundColor: selected
          ? mint
          : primary
          ? green
          : soft
          ? const Color(0xffecf3f1)
          : Colors.white,
      foregroundColor: primary
          ? Colors.white
          : soft
          ? ink
          : green,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      side: selected
          ? const BorderSide(color: green)
          : primary || soft
          ? null
          : const BorderSide(color: line),
      shape: rounded,
    ),
    onPressed: action,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected) const Icon(Icons.check, size: 17),
          Text(
            text,
            style: const TextStyle(
              fontFamily: "Roboto",
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    ),
  ),
);
Widget tag(String s, Color bg, Color fg, {IconData? icon, double radius = 7}) =>
    Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(child: Text(s, style: font(13, fg))),
        ],
      ),
    );
Widget titleRow(IconData icon, String label) => Padding(
  padding: const EdgeInsets.only(bottom: 7),
  child: Row(
    children: [
      Icon(icon, color: green, size: 18),
      const SizedBox(width: 6),
      Flexible(child: Text(label, style: font(15))),
    ],
  ),
);
AppBar bar(
  BuildContext context,
  String title, {
  bool back = false,
  List<Widget>? actions,
}) => AppBar(
  automaticallyImplyLeading: false,
  leadingWidth: back ? 68 : 56,
  leading: Center(
    child: back
        ? IconButton.filledTonal(
            style: IconButton.styleFrom(
              backgroundColor: mint,
              foregroundColor: green,
            ),
            tooltip: 'Back',
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.arrow_back),
          )
        : logo(35),
  ),
  title: Text(title, style: font(24, const Color(0xff00604c))),
  actions: actions,
);
Widget summary(
  String name,
  Data day, {
  List<Data>? takes,
  VoidCallback? details,
}) {
  final values = [
    for (final k in ['scene_number', 'id', 'camera', 'location'])
      takes?.map((e) => e[k]).toSet().length ?? 0,
  ];
  Widget info(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: Colors.white, size: 16),
      const SizedBox(width: 6),
      Flexible(
        child: Text(text, style: font(14, Colors.white, FontWeight.normal)),
      ),
    ],
  );
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 17, vertical: 14),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: takes != null
            ? const [Color(0xff103337), Color(0xff106159)]
            : const [Color(0xff065245), green],
      ),
      borderRadius: BorderRadius.circular(19),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(name, style: font(20, Colors.white))),
            if (details != null)
              InkWell(
                onTap: details,
                child: tag(
                  'Details ›',
                  Colors.white12,
                  Colors.white,
                  radius: 20,
                ),
              ),
          ],
        ),
        const SizedBox(height: 5),
        Wrap(
          direction: Axis.horizontal,
          spacing: 14,
          runSpacing: 5,
          children: [
            SizedBox(
              width: takes == null ? null : double.infinity,
              child: info(
                Icons.calendar_month_outlined,
                dateLabel(day['shooting_date']),
              ),
            ),
            info(Icons.location_on_outlined, day['location'] ?? ''),
          ],
        ),
        if (takes != null) ...[
          const Divider(color: Colors.white30, height: 22),
          Row(
            children: [
              for (int i = 0; i < 4; i++)
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      border: i == 0
                          ? null
                          : const Border(
                              left: BorderSide(color: Colors.white24),
                            ),
                    ),
                    child: Column(
                      children: [
                        Text(
                          values[i].toString(),
                          style: font(20, Colors.white),
                        ),
                        FittedBox(
                          child: Text(
                            ['Scenes', 'Takes', 'Cameras', 'Locations'][i],
                            style: font(12, Colors.white, FontWeight.normal),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    ),
  );
}

Widget takeCard(Data t, VoidCallback edit) {
  final ok = complete(t), accent = ok ? green : const Color(0xffe69b22);
  String val(String key) => t[key] == '' ? '—' : t[key];
  Widget number(String name, String value, Color color) => Text.rich(
    TextSpan(
      text: name + ' ',
      style: font(13, muted, FontWeight.w500),
      children: [TextSpan(text: value, style: font(20, color))],
    ),
  );
  return InkWell(
    onTap: edit,
    child: panel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 10,
                  children: [
                    number('Scene', t['scene_number'], ink),
                    Container(height: 26, width: 1, color: line),
                    number('Take', t['take_number'], green),
                  ],
                ),
              ),
              space,
              Text(
                clock(t['recorded_time'] ?? ''),
                style: font(13, muted, FontWeight.w500),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 5,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    tag("Cam ${t['camera']}", mint, green),
                    for (final k in ['Card', 'Clip'])
                      Text.rich(
                        TextSpan(
                          text: k + ' ',
                          style: font(13, muted, FontWeight.w500),
                          children: [
                            TextSpan(
                              text: val(k.toLowerCase() + '_number'),
                              style: font(13),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              tag(
                ok ? 'Completed' : 'Pending',
                ok ? mint : const Color(0xfffff1d5),
                ok ? green : const Color(0xff884600),
                icon: ok ? Icons.check : Icons.schedule,
                radius: 15,
              ),
            ],
          ),
          const Divider(height: 21, color: line),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              tag(
                t['shot'] ?? 'Shot',
                const Color(0xffecf0f5),
                const Color(0xff3a586d),
              ),
              Text(
                t['description'] ?? '',
                style: font(15, ink, FontWeight.normal),
              ),
            ],
          ),
          if ((t['comments'] ?? '') != '') ...[
            gap,
            Container(
              decoration: BoxDecoration(
                color: const Color(0xfffff4da),
                borderRadius: BorderRadius.circular(9),
              ),
              padding: const EdgeInsets.all(9),
              child: Row(
                children: [
                  const Icon(Icons.comment_outlined, color: green, size: 19),
                  space,
                  Expanded(
                    child: Text(
                      t['comments'],
                      style: font(
                        14,
                        const Color(0xff774609),
                        FontWeight.normal,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
      edge: accent,
      pad: 16,
    ),
  );
}

String clock(String raw) {
  final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(raw);
  if (m == null) return raw;
  final h = int.parse(m[1]!);
  return '${h % 12 == 0 ? 12 : h % 12}:${m[2]} ${h < 12 ? "AM" : "PM"}';
}
