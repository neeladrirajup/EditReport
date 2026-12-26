import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'dart:convert';

import 'package:excel/excel.dart' show Excel, TextCellValue;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'store.dart';

Future<Uint8List> report(String format, String title, List<Data> takes) async {
  const columns = [
    'project',
    'production',
    'director',
    'dop',
    'date',
    'by',
    'scene_number',
    'take_number',
    'camera',
    'card_number',
    'clip_number',
    'shot',
    'location',
    'description',
    'comments',
    'recorded_time',
  ];
  final table = [
    [
      'Project Name',
      'Production Name',
      'Director',
      'DOP',
      'Shooting Date',
      'Prepared By',
      'Scene',
      'Take',
      'Camera',
      'Card',
      'Clip',
      'Shot',
      'Location',
      'Description',
      'Comments',
      'Time',
      'Status',
    ],
    for (final t in takes)
      [
        for (final key in columns) (t[key] ?? '').toString(),
        complete(t) ? 'Completed' : 'Pending',
      ],
  ];
  if (format == 'csv') {
    String escape(String s) =>
        '"' +
        (RegExp(r'^\s*[=+@-]').hasMatch(s) ? "'" : '') +
        s.replaceAll('"', '""') +
        '"';
    return Uint8List.fromList(
      utf8.encode(
        '\uFEFF' + table.map((r) => r.map(escape).join(',')).join('\r\n'),
      ),
    );
  }
  if (format == 'xlsx') {
    final book = Excel.createExcel();
    for (final r in table) {
      book['Sheet1'].appendRow(r.map((s) => TextCellValue(s)).toList());
    }
    return Uint8List.fromList(book.encode()!);
  }
  final doc = pw.Document();
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4.landscape,
      maxPages: 500,
      header: (_) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Text(
              title,
              style: pw.TextStyle(fontSize: 17, fontWeight: pw.FontWeight.bold),
            ),
            if (takes.isNotEmpty)
              pw.Text(
                ['Production', 'Director', 'DOP']
                    .asMap()
                    .entries
                    .map((e) => e.value + ' ' + table[1][e.key + 1])
                    .join('    '),
              ),
          ],
        ),
      ),
      footer: (c) => pw.Text(
        'FinalTake    ' +
            c.pageNumber.toString() +
            ' / ' +
            c.pagesCount.toString(),
      ),
      build: (_) => [
        pw.TableHelper.fromTextArray(
          data: [
            table.first.skip(4).toList(),
            for (final r in table.skip(1)) r.skip(4).toList(),
          ],
          cellStyle: const pw.TextStyle(fontSize: 8),
          headerStyle: const pw.TextStyle(fontSize: 9),
        ),
      ],
    ),
  );
  return doc.save();
}

// Paint shaped text with Flutter's font fallback so local-script notes print offline.
Future<Uint8List> printSheets(
  Data project,
  List<Data> days,
  List<Data> records, {
  bool filtered = false,
}) async {
  final doc = pw.Document();
  const width = 1240, height = 1754;
  const green = Color(0xff00684d),
      ink = Color(0xff15373b),
      gray = Color(0xff445b61);
  int page = 0;
  for (final day in days) {
    final rows = records
        .where((r) => r['date'] == day['shooting_date'])
        .toList();
    late ui.PictureRecorder recorder;
    late Canvas canvas;
    double y = 0;
    void box(double x, double top, double w, double h, Color c) {
      canvas.drawRect(Rect.fromLTWH(x, top, w, h), Paint()..color = c);
    }

    TextPainter label(
      String s,
      double w,
      double size,
      Color color,
      bool strong, {
      int? max,
    }) {
      return TextPainter(
        text: TextSpan(
          text: s,
          style: TextStyle(
            fontSize: size,
            height: 1.28,
            color: color,
            fontWeight: strong ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: max,
        ellipsis: max == null ? null : '…',
      )..layout(maxWidth: w);
    }

    void fixed(
      String s,
      double top,
      double size,
      Color color, {
      double x = 76,
      double w = 1088,
      bool bold = false,
    }) {
      final t = label(s, w, size, color, bold, max: 1);
      t.paint(canvas, Offset(x, top));
      t.dispose();
    }

    void start() {
      page++;
      recorder = ui.PictureRecorder();
      canvas = Canvas(recorder);
      box(0, 0, 1240, 1754, Colors.white);
      box(50, 50, 1140, 138, green);
      fixed(
        'FinalTake   /   ' + (filtered ? 'Filtered takes' : 'Shooting report'),
        69,
        24,
        Colors.white,
      );
      fixed(project['name'], 110, 42, Colors.white, bold: true, w: 810);
      fixed(
        day['shooting_date'],
        118,
        28,
        Colors.white,
        x: 944,
        w: 219,
        bold: true,
      );
      fixed(
        'Production   ' +
            (project['production'] ?? '') +
            '     Director   ' +
            (project['director'] ?? '') +
            '     DOP   ' +
            (project['dop'] ?? ''),
        210,
        23,
        ink,
        bold: true,
      );
      fixed(
        'Prepared by   ' +
            (day['prepared_by'] ?? '') +
            '     ·     ' +
            rows.length.toString() +
            ' takes     ·     ' +
            rows.where(complete).length.toString() +
            ' completed',
        254,
        23,
        gray,
      );
      box(50, 304, 1140, 2, green);
      y = 330;
    }

    Future<void> finish() async {
      box(50, 1655, 1140, 2, green);
      fixed(
        'FinalTake   ·   From Action to Edit.                                     ' +
            day['shooting_date'] +
            '                Page ' +
            page.toString(),
        1678,
        22,
        gray,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, height);
      picture.dispose();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final pageImage = pw.MemoryImage(bytes!.buffer.asUint8List());
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (_) => pw.Image(pageImage, fit: pw.BoxFit.contain),
        ),
      );
    }

    Future<void> line(String s, {bool bold = false, Color color = ink}) async {
      final t = label(s, 1082, bold ? 27 : 24, color, bold);
      final metrics = t.computeLineMetrics();
      int at = 0;
      while (at < metrics.length) {
        final top = at == 0 ? 0.0 : metrics[at].baseline - metrics[at].ascent;
        int end = at;
        while (end < metrics.length &&
            y + metrics[end].baseline + metrics[end].descent - top < 1620) {
          end++;
        }
        if (end == at) {
          await finish();
          start();
          continue;
        }
        final extent =
            metrics[end - 1].baseline + metrics[end - 1].descent - top;
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(75, y, 1090, extent + 1));
        t.paint(canvas, Offset(76, y - top));
        canvas.restore();
        y += extent + 10;
        at = end;
      }
      t.dispose();
    }

    start();
    if (rows.isEmpty) await line('No takes');
    String? visit;
    for (final t in rows) {
      if (y > 1430) {
        await finish();
        start();
        visit = null;
      }
      if (visit != t['visit_id'] || visit == null) {
        visit = t['visit_id'];
        await line(t['location'] ?? '', bold: true, color: green);
      }
      await line(
        'Scene ' +
            t['scene_number'] +
            '     Take ' +
            t['take_number'] +
            '     ·     ' +
            (t['shot'] ?? '') +
            '     ·     ' +
            (complete(t) ? 'Completed' : 'Pending'),
        bold: true,
      );
      await line(
        'Camera ' +
            t['camera'] +
            '     Card ' +
            t['card_number'] +
            '     Clip ' +
            t['clip_number'] +
            '     ' +
            (t['recorded_time'] ?? ''),
        color: gray,
      );
      if ((t['description'] ?? '') != '') await line(t['description']);
      if ((t['comments'] ?? '') != '')
        await line(
          'Comments   ' + t['comments'],
          color: const Color(0xff804b04),
        );
      box(76, y + 3, 1088, 1, const Color(0xffc4d5d1));
      y += 22;
    }
    await finish();
  }
  return doc.save();
}
