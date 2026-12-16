import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../data/database.dart';
import '../data/duty_catalog.dart';
import '../util/time.dart' as t;
import 'alarm_pdf.dart';

const _weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

/// Dienstplan als PDF-Aushang.
///
/// [perCategory]: je Kategorie ein eigener Abschnitt, sonst eine
/// gemeinsame Tabelle. [typeColumn]: Spalte mit Kategorie bzw. Dienstart.
Future<Uint8List> buildDutyPlanPdf({
  required List<Exercise> exercises,
  required DutyCatalog catalog,
  required String title,
  required String organisation,
  required DutyLabel label,
  bool perCategory = false,
  bool typeColumn = true,
  PdfFonts? fonts,
  DateTime? now,
}) async {
  final f = fonts ?? await PdfFonts.load();
  final doc = pw.Document(title: title, author: organisation);
  final list = [...exercises]..sort((a, b) {
      final d = a.date.compareTo(b.date);
      return d != 0 ? d : a.startMinutes.compareTo(b.startMinutes);
    });

  pw.Widget table(List<Exercise> rows, {required bool withCategory}) {
    final col = typeColumn ? (withCategory ? 'Kategorie · Dienstart' : 'Dienstart') : null;
    return pw.TableHelper.fromTextArray(
      headers: ['Datum', 'Zeit', 'Dienst', ?col, 'Einheit', 'Ort'],
      data: [
        for (final e in rows)
          () {
            final (c, ty) = catalog.resolve(e);
            return [
              '${_weekdays[e.date.weekday - 1]}, ${t.date(e.date)}',
              '${t.clock(e.startMinutes)}${e.endMinutes == null ? '' : '–${t.clock(e.endMinutes!)}'}',
              dutyLabel(e, label).text,
              if (col != null) [if (withCategory && c != null) c.name, ?ty?.name].join(' · '),
              e.unit ?? '',
              e.location ?? '',
            ];
          }(),
      ],
      headerStyle: pw.TextStyle(font: f.bold, color: PdfColors.white, fontSize: 9),
      headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFC8102E)),
      cellStyle: const pw.TextStyle(fontSize: 9),
      oddRowDecoration: const pw.BoxDecoration(color: PdfColors.grey100),
      columnWidths: {
        0: const pw.FixedColumnWidth(80),
        1: const pw.FixedColumnWidth(60),
        2: const pw.FlexColumnWidth(3),
        if (col != null) 3: const pw.FlexColumnWidth(2),
      },
      cellAlignment: pw.Alignment.topLeft,
    );
  }

  List<pw.Widget> body() {
    if (list.isEmpty) return [pw.Text('Keine Termine für diese Auswahl.')];
    if (!perCategory) return [table(list, withCategory: true)];
    final groups = <(String, PdfColor?), List<Exercise>>{};
    for (final c in catalog.categories) {
      final rows = list.where((e) => catalog.resolve(e).$1?.id == c.id).toList();
      if (rows.isNotEmpty) groups[(c.name, PdfColor.fromInt(c.color))] = rows;
    }
    final none = list.where((e) => catalog.resolve(e).$1 == null).toList();
    if (none.isNotEmpty) groups[('Ohne Kategorie', null)] = none;
    return [
      for (final g in groups.entries) ...[
        pw.SizedBox(height: 10),
        pw.Row(children: [
          if (g.key.$2 != null) pw.Container(width: 10, height: 10, margin: const pw.EdgeInsets.only(right: 6), color: g.key.$2),
          pw.Text(g.key.$1, style: pw.TextStyle(font: f.bold, fontSize: 12)),
        ]),
        pw.SizedBox(height: 4),
        table(g.value, withCategory: false),
      ],
    ];
  }

  doc.addPage(pw.MultiPage(
    theme: pw.ThemeData.withFont(base: f.regular, bold: f.bold),
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(32),
    header: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(organisation, style: const pw.TextStyle(fontSize: 10, color: PdfColors.grey700)),
      pw.Text(title, style: pw.TextStyle(font: f.bold, fontSize: 20)),
      pw.SizedBox(height: 8),
    ]),
    footer: (ctx) => pw.Align(
      alignment: pw.Alignment.centerRight,
      child: pw.Text('Stand ${t.date(now ?? DateTime.now())} · Seite ${ctx.pageNumber}/${ctx.pagesCount}', style: const pw.TextStyle(fontSize: 8)),
    ),
    build: (_) => body(),
  ));
  return doc.save();
}
