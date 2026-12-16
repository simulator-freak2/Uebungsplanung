import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';

import '../data/database.dart';
import '../data/duty_catalog.dart';
import '../data/repositories.dart';
import '../pdf/duty_plan_pdf.dart';
import '../ui/widgets.dart';
import '../util/ical.dart';

enum DutyExportFormat { pdf, print, ical }

/// Auswahl für den Export des Dienstplans.
class DutyExportSelection {
  DutyExportSelection(this.catalog, this.keys);
  final DutyCatalog catalog;

  /// Ausgewählte Filterschlüssel (siehe [DutyCatalog.keyOf]).
  final Set<String> keys;

  static Set<String> keysOfCategory(DutyCategoryEntry c) => {for (final t in c.types) t.id, '${c.id}:'};

  /// Alle Schlüssel der nicht ausgeblendeten Kategorien.
  factory DutyExportSelection.fromHidden(DutyCatalog catalog, Set<String> hiddenCategories) => DutyExportSelection(catalog, {
        for (final c in catalog.categories)
          if (!hiddenCategories.contains(c.id)) ...keysOfCategory(c),
        if (!hiddenCategories.contains(DutyCatalog.noneKey)) DutyCatalog.noneKey,
      });

  List<Exercise> apply(List<Exercise> list) => [for (final e in list) if (keys.contains(catalog.keyOf(e))) e];
}

/// Dialog „Dienstplan exportieren“: Format, Kategorien und Dienstarten,
/// Anzeige von Titel bzw. Thema, Gliederung des Aushangs.
Future<void> showDutyExportDialog(
  BuildContext context, {
  required int year,
  required List<Exercise> exercises,
  required DutyCatalog catalog,
  required DutyLabel label,
  required Set<String> hiddenCategories,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _DutyExportDialog(year: year, exercises: exercises, catalog: catalog, label: label, hidden: hiddenCategories),
    );

class _DutyExportDialog extends StatefulWidget {
  const _DutyExportDialog({required this.year, required this.exercises, required this.catalog, required this.label, required this.hidden});
  final int year;
  final List<Exercise> exercises;
  final DutyCatalog catalog;
  final DutyLabel label;
  final Set<String> hidden;

  @override
  State<_DutyExportDialog> createState() => _DutyExportDialogState();
}

class _DutyExportDialogState extends State<_DutyExportDialog> {
  late final DutyCatalog cat = widget.catalog;
  late final _sel = DutyExportSelection.fromHidden(cat, widget.hidden);
  late DutyLabel _label = widget.label;
  DutyExportFormat _format = DutyExportFormat.pdf;
  bool _perCategory = false;
  bool _typeColumn = true;
  bool _busy = false;

  late final bool _hasNone = widget.exercises.any((e) => cat.keyOf(e) == DutyCatalog.noneKey);
  List<Exercise> get _result => _sel.apply(widget.exercises);

  String get _title {
    final chosen = [for (final c in cat.categories) if (_sel.keys.any(DutyExportSelection.keysOfCategory(c).contains)) c.name];
    final all = chosen.length == cat.categories.length;
    return 'Dienstplan ${widget.year}${all || chosen.isEmpty ? '' : ' · ${chosen.join(', ')}'}';
  }

  String get _fileName => _title.replaceAll(' · ', '_').replaceAll(RegExp(r'[^\wÄÖÜäöüß-]+'), '_');

  Future<void> _run() async {
    final repo = AppScope.of(context);
    setState(() => _busy = true);
    try {
      final org = await repo.settings.get(SettingsRepository.orgName) ?? '';
      final list = _result;
      switch (_format) {
        case DutyExportFormat.ical:
          final text = buildIcal(exercises: list, catalog: cat, label: _label, organisation: org);
          final uri = await FilePicker.saveFile(fileName: '$_fileName.ics', bytes: utf8.encode(text), mimeType: 'text/calendar');
          if (uri == null) return;
        case DutyExportFormat.pdf || DutyExportFormat.print:
          final bytes = await buildDutyPlanPdf(
            exercises: list,
            catalog: cat,
            title: _title,
            organisation: org,
            label: _label,
            perCategory: _perCategory,
            typeColumn: _typeColumn,
          );
          if (_format == DutyExportFormat.print) {
            await Printing.layoutPdf(onLayout: (_) async => bytes, name: _title);
          } else {
            final uri = await FilePicker.saveFile(fileName: '$_fileName.pdf', bytes: bytes, mimeType: 'application/pdf');
            if (uri == null) return;
          }
      }
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);
      messenger.showSnackBar(SnackBar(content: Text(_format == DutyExportFormat.print ? 'An den Drucker gesendet' : 'Dienstplan gespeichert (${list.length} Termine)')));
    } catch (e) {
      if (mounted) showMessage(context, 'Export nicht möglich: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggle(Set<String> keys, bool on) => setState(() => on ? _sel.keys.addAll(keys) : _sel.keys.removeAll(keys));

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12, fontWeight: FontWeight.w600);
    final count = _result.length;
    Widget heading(String s) => Padding(padding: const EdgeInsets.only(top: 14, bottom: 6), child: Text(s, style: muted));
    return AlertDialog(
      title: Text('Dienstplan ${widget.year} exportieren'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            heading('Format'),
            SegmentedButton<DutyExportFormat>(
              segments: const [
                ButtonSegment(value: DutyExportFormat.pdf, icon: Icon(Icons.picture_as_pdf_outlined), label: Text('PDF-Aushang')),
                ButtonSegment(value: DutyExportFormat.print, icon: Icon(Icons.print_outlined), label: Text('Drucken')),
                ButtonSegment(value: DutyExportFormat.ical, icon: Icon(Icons.event_outlined), label: Text('iCal')),
              ],
              selected: {_format},
              onSelectionChanged: (s) => setState(() => _format = s.first),
            ),
            heading('Kategorien und Dienstarten'),
            for (final c in cat.categories) ...[
              CheckboxListTile(
                key: Key('export-cat-${c.id}'),
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                tristate: true,
                value: switch (DutyExportSelection.keysOfCategory(c).where(_sel.keys.contains).length) {
                  0 => false,
                  final n when n == DutyExportSelection.keysOfCategory(c).length => true,
                  _ => null,
                },
                onChanged: (v) => _toggle(DutyExportSelection.keysOfCategory(c), v ?? false),
                title: Row(children: [
                  Container(width: 12, height: 12, decoration: BoxDecoration(color: Color(c.color), borderRadius: BorderRadius.circular(3))),
                  const SizedBox(width: 8),
                  Flexible(child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.only(left: 36),
                child: Wrap(spacing: 6, runSpacing: 4, children: [
                  for (final t in c.types)
                    FilterChip(
                      key: Key('export-type-${t.id}'),
                      label: Text(t.name),
                      selected: _sel.keys.contains(t.id),
                      onSelected: (v) => _toggle({t.id}, v),
                    ),
                ]),
              ),
            ],
            if (_hasNone)
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _sel.keys.contains(DutyCatalog.noneKey),
                onChanged: (v) => _toggle({DutyCatalog.noneKey}, v ?? false),
                title: const Text('Ohne Kategorie'),
              ),
            heading('Im Feld „Dienst“ anzeigen'),
            DutyLabelSwitch(value: _label, onChanged: (v) => setState(() => _label = v)),
            if (_format != DutyExportFormat.ical) ...[
              heading('Aushang'),
              SegmentedButton<bool>(
                segments: const [
                  ButtonSegment(value: false, label: Text('Eine Tabelle')),
                  ButtonSegment(value: true, label: Text('Abschnitt je Kategorie')),
                ],
                selected: {_perCategory},
                onSelectionChanged: (s) => setState(() => _perCategory = s.first),
              ),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _typeColumn,
                onChanged: (v) => setState(() => _typeColumn = v ?? true),
                title: Text(_perCategory ? 'Spalte „Dienstart“' : 'Spalte „Kategorie · Dienstart“'),
              ),
            ] else
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text('Kategorie und Dienstart stehen im Kalender unter „Kategorien“.', style: muted.copyWith(fontWeight: FontWeight.w400)),
              ),
          ]),
        ),
      ),
      actions: [
        Text('$count Termine', style: muted),
        const SizedBox(width: 8),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
        FilledButton(
          key: const Key('export-run'),
          onPressed: _busy || count == 0 ? null : _run,
          child: Text(switch (_format) {
            DutyExportFormat.pdf => 'PDF speichern',
            DutyExportFormat.print => 'Drucken',
            DutyExportFormat.ical => 'iCal speichern',
          }),
        ),
      ],
    );
  }
}

/// Umschalter Titel / Thema / Titel – Thema.
class DutyLabelSwitch extends StatelessWidget {
  const DutyLabelSwitch({super.key, required this.value, required this.onChanged});
  final DutyLabel value;
  final ValueChanged<DutyLabel> onChanged;

  @override
  Widget build(BuildContext context) => SegmentedButton<DutyLabel>(
        showSelectedIcon: false,
        segments: [for (final l in DutyLabel.values) ButtonSegment(value: l, label: Text(l.label))],
        selected: {value},
        onSelectionChanged: (s) => onChanged(s.first),
      );
}
