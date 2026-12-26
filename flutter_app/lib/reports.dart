import 'dart:convert';
import 'dart:typed_data';
import 'package:excel/excel.dart' hide Data;
import 'package:pdf/widgets.dart' as pw;
import 'package:pdf/pdf.dart';
import 'store.dart';

Future<Uint8List> report(String format, String title, List<Data> takes) async {
  const columns = [
    'project','production','director','dop','date','by', 'scene_number',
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
      'Project Name','Production Name','Director','DOP','Shooting Date','Prepared By','Scene',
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
      header: (_) => pw.Padding(padding:const pw.EdgeInsets.only(bottom:10),child:pw.Column(crossAxisAlignment:pw.CrossAxisAlignment.start,children:[pw.Text(title,style:pw.TextStyle(fontSize:17,fontWeight:pw.FontWeight.bold)),if(takes.isNotEmpty)pw.Text(['Production','Director','DOP'].asMap().entries.map((e)=>e.value+' '+table[1][e.key+1]).join('    '))])),footer:(c)=>pw.Text('FinalTake    '+c.pageNumber.toString()+' / '+c.pagesCount.toString()),
      build: (_) => [
        pw.TableHelper.fromTextArray(
          data:[table.first.skip(4).toList(),for(final r in table.skip(1))r.skip(4).toList()],
          cellStyle: const pw.TextStyle(fontSize: 8),
          headerStyle: const pw.TextStyle(fontSize: 9),
        ),
      ],
    ),
  );
  return doc.save();
}
