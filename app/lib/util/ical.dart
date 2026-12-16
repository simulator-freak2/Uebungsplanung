import 'dart:convert';

import '../data/database.dart';
import '../data/duty_catalog.dart';

/// Dienstplan als iCalendar-Datei (RFC 5545), z. B. zum Abonnieren in
/// Outlook, Google Kalender oder auf dem Handy.
///
/// Zeiten gelten in Europe/Berlin. Ohne Ende wird eine Dauer von zwei
/// Stunden angenommen; ein Ende vor dem Beginn liegt am Folgetag.
String buildIcal({
  required List<Exercise> exercises,
  required DutyCatalog catalog,
  required DutyLabel label,
  String organisation = '',
  DateTime? now,
}) {
  final stamp = _utc(now ?? DateTime.now());
  final lines = <String>[
    'BEGIN:VCALENDAR',
    'VERSION:2.0',
    'PRODID:-//Uebungsplaner//Dienstplan//DE',
    'CALSCALE:GREGORIAN',
    'METHOD:PUBLISH',
    if (organisation.isNotEmpty) 'X-WR-CALNAME:${_text('Dienstplan $organisation')}',
    'X-WR-TIMEZONE:Europe/Berlin',
    ..._vtimezone,
  ];
  for (final e in exercises) {
    final (c, ty) = catalog.resolve(e);
    final start = e.startMinutes;
    var end = e.endMinutes ?? start + 120;
    if (end <= start) end += 1440;
    final desc = [
      if (dutyLabel(e, label).text != e.title) e.title,
      if (e.topic != null && label == DutyLabel.title) 'Thema: ${e.topic}',
      if (e.unit != null) 'Einheit: ${e.unit}',
    ].join('\n');
    lines.addAll([
      'BEGIN:VEVENT',
      'UID:${e.id}@uebungsplaner',
      'DTSTAMP:$stamp',
      'DTSTART;TZID=Europe/Berlin:${_local(e.date, start)}',
      'DTEND;TZID=Europe/Berlin:${_local(e.date, end)}',
      'SUMMARY:${_text(dutyLabel(e, label).text)}',
      if (e.location != null) 'LOCATION:${_text(e.location!)}',
      if (desc.isNotEmpty) 'DESCRIPTION:${_text(desc)}',
      if (c != null) 'CATEGORIES:${[c.name, ?ty?.name].map(_text).join(',')}',
      'END:VEVENT',
    ]);
  }
  lines.add('END:VCALENDAR');
  return '${lines.map(_fold).join('\r\n')}\r\n';
}

String _two(int n) => n.toString().padLeft(2, '0');

String _utc(DateTime d) {
  final u = d.toUtc();
  return '${u.year}${_two(u.month)}${_two(u.day)}T${_two(u.hour)}${_two(u.minute)}${_two(u.second)}Z';
}

String _local(DateTime date, int minutes) {
  final d = DateTime(date.year, date.month, date.day).add(Duration(minutes: minutes));
  return '${d.year}${_two(d.month)}${_two(d.day)}T${_two(d.hour)}${_two(d.minute)}00';
}

/// Sonderzeichen in Textwerten maskieren.
String _text(String s) =>
    s.replaceAll(r'\', r'\\').replaceAll(';', r'\;').replaceAll(',', r'\,').replaceAll('\r\n', r'\n').replaceAll('\n', r'\n');

/// Zeilen über 75 Byte umbrechen (Folgezeile beginnt mit Leerzeichen).
String _fold(String line) {
  if (utf8.encode(line).length <= 75) return line;
  final out = StringBuffer();
  var count = 0;
  for (final rune in line.runes) {
    final ch = String.fromCharCode(rune);
    final len = utf8.encode(ch).length;
    if (count + len > 75) {
      out.write('\r\n ');
      count = 1;
    }
    out.write(ch);
    count += len;
  }
  return out.toString();
}

const _vtimezone = [
  'BEGIN:VTIMEZONE',
  'TZID:Europe/Berlin',
  'BEGIN:DAYLIGHT',
  'TZOFFSETFROM:+0100',
  'TZOFFSETTO:+0200',
  'TZNAME:CEST',
  'DTSTART:19700329T020000',
  'RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU',
  'END:DAYLIGHT',
  'BEGIN:STANDARD',
  'TZOFFSETFROM:+0200',
  'TZOFFSETTO:+0100',
  'TZNAME:CET',
  'DTSTART:19701025T030000',
  'RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU',
  'END:STANDARD',
  'END:VTIMEZONE',
];
