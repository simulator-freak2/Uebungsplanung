import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/duty_catalog.dart';
import '../data/exercise_repository.dart';
import '../ui/widgets.dart';
import '../util/time.dart' as t;
import 'duty_categories_page.dart';
import 'duty_export_dialog.dart';
import 'exercises/exercise_detail_page.dart';
import 'exercises/exercises_page.dart';

const monthNames = ['Januar', 'Februar', 'März', 'April', 'Mai', 'Juni', 'Juli', 'August', 'September', 'Oktober', 'November', 'Dezember'];
const _weekdays = ['Mo', 'Di', 'Mi', 'Do', 'Fr', 'Sa', 'So'];

/// Einstellungen des Dienstplans, gespeichert pro Gerät.
abstract final class DutyPlanKeys {
  static const label = 'dienstplan_anzeige';
  static const view = 'dienstplan_ansicht';
  static const hidden = 'dienstplan_ausgeblendet';
}

/// Jahresdienstplan mit Jahres- und Monatsansicht. Termine lassen sich per
/// Drag & Drop verschieben.
class DutyPlanPage extends StatefulWidget {
  const DutyPlanPage({super.key});

  @override
  State<DutyPlanPage> createState() => _DutyPlanPageState();
}

class _DutyPlanPageState extends State<DutyPlanPage> {
  late final repo = AppScope.of(context);
  late final _all = repo.exercises.watchAll();
  late final _catalog = repo.duty.watchCatalog();

  /// `null` = automatisch: Jahr der nächsten anstehenden Übung.
  int? _chosenYear;
  int _year = DateTime.now().year;
  int _month = DateTime.now().month;
  bool _monthView = false;
  DutyLabel _label = DutyLabel.title;

  /// Ausgeblendete Kategorien ([DutyCatalog.noneKey] = ohne Kategorie).
  Set<String> _hidden = {};

  bool _prefsLoaded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_prefsLoaded) {
      _prefsLoaded = true;
      _loadPrefs();
    }
  }

  Future<void> _loadPrefs() async {
    final s = AppScope.of(context).settings;
    final label = await s.get(DutyPlanKeys.label);
    final view = await s.get(DutyPlanKeys.view);
    final hidden = await s.get(DutyPlanKeys.hidden);
    if (!mounted) return;
    setState(() {
      _label = DutyLabel.parse(label);
      _monthView = view == 'monat';
      try {
        _hidden = {for (final h in jsonDecode(hidden ?? '[]') as List) '$h'};
      } catch (_) {}
    });
  }

  void _setLabel(DutyLabel l) {
    setState(() => _label = l);
    repo.settings.set(DutyPlanKeys.label, l.key);
  }

  void _setMonthView(bool v) {
    setState(() => _monthView = v);
    repo.settings.set(DutyPlanKeys.view, v ? 'monat' : 'jahr');
  }

  void _setHidden(Set<String> h) {
    setState(() => _hidden = h);
    repo.settings.set(DutyPlanKeys.hidden, jsonEncode(h.toList()));
  }

  void _open(String id) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ExerciseDetailPage(exerciseId: id)));

  Future<void> _new(DateTime date) async {
    final id = await showExerciseDialog(context, date: date);
    if (id != null) _open(id);
  }

  DateTime _newDateIn(int month) {
    final now = DateTime.now();
    return (_year == now.year && month == now.month) ? now.add(const Duration(days: 7)) : DateTime(_year, month, 1);
  }

  /// Verschiebt einen Termin und bietet „Rückgängig“ an.
  Future<void> _move(Exercise e, DateTime date) async {
    final old = e.date;
    if (DateUtils.isSameDay(old, date)) return;
    await repo.exercises.moveTo(e.id, date);
    if (!mounted) return;
    final approved = e.status == ExerciseStatus.approved;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('„${e.title}“ verschoben auf ${_weekdays[date.weekday - 1]}, ${t.date(date)}${approved ? ' · Freigabe bleibt bestehen' : ''}'),
      action: SnackBarAction(label: 'Rückgängig', onPressed: () => repo.exercises.moveTo(e.id, old)),
    ));
  }

  /// In der Jahresansicht auf einen anderen Monat gezogen: Tag wählen.
  Future<void> _moveToMonth(Exercise e, int month) async {
    if (e.date.year == _year && e.date.month == month) return;
    final last = DateTime(_year, month + 1, 0);
    // Vorschlag: gleicher Wochentag in derselben Woche des Monats
    // (2. Dienstag bleibt 2. Dienstag).
    final initial = t.moveToMonth(e.date, _year, month);
    final d = await showDatePicker(
      context: context,
      helpText: '„${e.title}“ verschieben',
      confirmText: 'Verschieben',
      initialDate: initial,
      firstDate: DateTime(_year, month, 1),
      lastDate: last,
    );
    if (d != null) await _move(e, d);
  }

  void _shiftMonth(int delta) => setState(() {
        final d = DateTime(_year, _month + delta);
        _year = d.year;
        _month = d.month;
        _chosenYear = _year;
      });

  @override
  Widget build(BuildContext context) {
    final canEdit = !AppScope.sessionOf(context).readOnly;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: StreamView<DutyCatalog>(
        stream: _catalog,
        builder: (context, cat) => StreamView<List<Exercise>>(
          stream: _all,
          builder: (context, all) {
            if (_chosenYear == null) {
              final now = DateTime.now();
              final next = all.where((e) => !e.date.isBefore(DateTime(now.year, now.month, now.day))).firstOrNull;
              _year = next?.date.year ?? now.year;
              _month = next?.date.month ?? now.month;
            }
            final yearList = all.where((e) => e.date.year == _year).toList();
            String catKey(Exercise e) => cat.resolve(e).$1?.id ?? DutyCatalog.noneKey;
            final list = yearList.where((e) => !_hidden.contains(catKey(e))).toList();
            final hasNone = yearList.any((e) => catKey(e) == DutyCatalog.noneKey);
            final ctx = _PlanContext(cat, _label, canEdit, _open);
            return ListView(
              padding: const EdgeInsets.only(bottom: 32),
              children: [
                PageHeader(
                  title: 'Dienstplan $_year',
                  subtitle: '${list.length} von ${yearList.length} Terminen · Klick öffnet die Übung${canEdit ? ', Ziehen verschiebt den Termin' : ''}',
                  actions: [
                    IconButton(tooltip: 'Vorjahr', onPressed: () => setState(() => _chosenYear = --_year), icon: const Icon(Icons.chevron_left)),
                    IconButton(tooltip: 'Folgejahr', onPressed: () => setState(() => _chosenYear = ++_year), icon: const Icon(Icons.chevron_right)),
                    FilledButton.tonalIcon(
                      key: const Key('duty-export'),
                      onPressed: yearList.isEmpty
                          ? null
                          : () => showDutyExportDialog(context, year: _year, exercises: yearList, catalog: cat, label: _label, hiddenCategories: _hidden),
                      icon: const Icon(Icons.ios_share),
                      label: const Text('Exportieren'),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Wrap(spacing: 16, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                            for (final c in cat.categories)
                              FilterChip(
                                key: Key('plan-cat-${c.id}'),
                                avatar: Container(width: 12, height: 12, decoration: BoxDecoration(color: Color(c.color), borderRadius: BorderRadius.circular(3))),
                                label: Text(c.name),
                                selected: !_hidden.contains(c.id),
                                showCheckmark: false,
                                onSelected: (v) => _setHidden(v ? ({..._hidden}..remove(c.id)) : {..._hidden, c.id}),
                              ),
                            if (hasNone)
                              FilterChip(
                                label: const Text('Ohne Kategorie'),
                                selected: !_hidden.contains(DutyCatalog.noneKey),
                                showCheckmark: false,
                                onSelected: (v) => _setHidden(v ? ({..._hidden}..remove(DutyCatalog.noneKey)) : {..._hidden, DutyCatalog.noneKey}),
                              ),
                            if (cat.isEmpty)
                              TextButton.icon(
                                onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DutyCategoriesPage())),
                                icon: const Icon(Icons.category_outlined),
                                label: const Text('Kategorien anlegen'),
                              ),
                          ]),
                          DutyLabelSwitch(value: _label, onChanged: _setLabel),
                          SegmentedButton<bool>(
                            key: const Key('plan-view'),
                            showSelectedIcon: false,
                            segments: const [
                              ButtonSegment(value: false, label: Text('Jahr')),
                              ButtonSegment(value: true, label: Text('Monat')),
                            ],
                            selected: {_monthView},
                            onSelectionChanged: (s) => _setMonthView(s.first),
                          ),
                        ]),
                        const SizedBox(height: 10),
                        _Legend(cat),
                      ]),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: _monthView ? _monthGrid(ctx, list) : _yearGrid(ctx, list),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _yearGrid(_PlanContext ctx, List<Exercise> list) {
    final c = Theme.of(context).colorScheme;
    return LayoutBuilder(builder: (context, box) {
      final cols = (box.maxWidth / 260).floor().clamp(1, 6);
      final w = (box.maxWidth - (cols - 1) * 12) / cols;
      return Wrap(spacing: 12, runSpacing: 12, children: [
        for (var m = 1; m <= 12; m++)
          SizedBox(
            width: w,
            child: DragTarget<Exercise>(
              onWillAcceptWithDetails: (d) => !(d.data.date.year == _year && d.data.date.month == m),
              onAcceptWithDetails: (d) => _moveToMonth(d.data, m),
              builder: (context, candidates, _) => Card(
                color: candidates.isEmpty ? null : c.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 10),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(children: [
                      Expanded(
                        child: InkWell(
                          onTap: () => setState(() {
                            _month = m;
                            _chosenYear = _year;
                            _setMonthView(true);
                          }),
                          child: Text(monthNames[m - 1], style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                        ),
                      ),
                      if (ctx.canEdit)
                        IconButton(
                          tooltip: 'Termin in ${monthNames[m - 1]} anlegen',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add, size: 18),
                          onPressed: () => _new(_newDateIn(m)),
                        ),
                    ]),
                    for (final e in list.where((e) => e.date.month == m))
                      Padding(padding: const EdgeInsets.only(bottom: 5, right: 6), child: _EventChip(ctx, e, withDate: true)),
                    if (!list.any((e) => e.date.month == m)) Text('–', style: TextStyle(color: c.onSurfaceVariant)),
                  ]),
                ),
              ),
            ),
          ),
      ]);
    });
  }

  Widget _monthGrid(_PlanContext ctx, List<Exercise> list) {
    final c = Theme.of(context).colorScheme;
    final first = DateTime(_year, _month, 1);
    final offset = first.weekday - 1;
    final days = DateUtils.getDaysInMonth(_year, _month);
    final cells = ((offset + days) / 7).ceil() * 7;
    final today = DateUtils.dateOnly(DateTime.now());
    final byDay = <int, List<Exercise>>{};
    for (final e in list.where((e) => e.date.month == _month)) {
      byDay.putIfAbsent(e.date.day, () => []).add(e);
    }
    Widget grid(double width) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            for (final w in _weekdays)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 0, 6, 4),
                  child: Text(w.toUpperCase(), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: c.onSurfaceVariant, letterSpacing: 0.6)),
                ),
              ),
          ]),
          for (var row = 0; row < cells ~/ 7; row++)
            IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (var col = 0; col < 7; col++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(2),
                      child: () {
                        final day = row * 7 + col - offset + 1;
                        if (day < 1 || day > days) return const SizedBox(height: 96);
                        final date = DateTime(_year, _month, day);
                        return DragTarget<Exercise>(
                          key: Key('day-$day'),
                          onWillAcceptWithDetails: (d) => !DateUtils.isSameDay(d.data.date, date),
                          onAcceptWithDetails: (d) => _move(d.data, date),
                          builder: (context, candidates, _) => InkWell(
                            onDoubleTap: ctx.canEdit ? () => _new(date) : null,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              constraints: const BoxConstraints(minHeight: 96),
                              padding: const EdgeInsets.all(4),
                              decoration: BoxDecoration(
                                color: candidates.isNotEmpty ? c.primaryContainer : c.surface,
                                border: Border.all(color: date == today ? c.primary : c.outlineVariant, width: date == today ? 2 : 1),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                Text('$day', style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: col >= 5 ? c.primary : c.onSurfaceVariant)),
                                for (final e in byDay[day] ?? const <Exercise>[])
                                  Padding(padding: const EdgeInsets.only(top: 3), child: _EventChip(ctx, e, withDate: false)),
                              ]),
                            ),
                          ),
                        );
                      }(),
                    ),
                  ),
              ]),
            ),
        ]);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            IconButton(tooltip: 'Vormonat', onPressed: () => _shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
            Expanded(
              child: Text('${monthNames[_month - 1]} $_year',
                  textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            ),
            if (ctx.canEdit)
              IconButton(tooltip: 'Termin in ${monthNames[_month - 1]} anlegen', onPressed: () => _new(_newDateIn(_month)), icon: const Icon(Icons.add)),
            IconButton(tooltip: 'Folgemonat', onPressed: () => _shiftMonth(1), icon: const Icon(Icons.chevron_right)),
          ]),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, box) => box.maxWidth >= 640
                ? grid(box.maxWidth)
                : SingleChildScrollView(scrollDirection: Axis.horizontal, child: SizedBox(width: 640, child: grid(640))),
          ),
          if (ctx.canEdit)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text('Termin auf einen Tag ziehen, um ihn zu verschieben. Die Uhrzeit bleibt. Doppelklick auf einen Tag legt einen Termin an.',
                  style: TextStyle(fontSize: 12, color: c.onSurfaceVariant)),
            ),
        ]),
      ),
    );
  }
}

class _PlanContext {
  _PlanContext(this.catalog, this.label, this.canEdit, this.open);
  final DutyCatalog catalog;
  final DutyLabel label;
  final bool canEdit;
  final void Function(String id) open;
}

/// Termin im Dienstplan: Farbe der Kategorie, Kürzel der Dienstart, Text
/// je nach Anzeige. Ziehbar, wenn Bearbeiten erlaubt ist.
class _EventChip extends StatelessWidget {
  const _EventChip(this.ctx, this.e, {required this.withDate});
  final _PlanContext ctx;
  final Exercise e;
  final bool withDate;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final (cat, type) = ctx.catalog.resolve(e);
    final l = dutyLabel(e, ctx.label);
    final color = cat == null ? c.outline : Color(cat.color);
    Widget chip({double? width}) => Material(
          color: c.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            onTap: () => ctx.open(e.id),
            child: Container(
              width: width,
              decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 3))),
              padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (withDate) Text('${t.two(e.date.day)}.${t.two(e.date.month)}. ', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5)),
                if (e.status == ExerciseStatus.approved)
                  const Padding(padding: EdgeInsets.only(right: 3, top: 1), child: Icon(Icons.check, size: 13, color: Color(0xFF1F7A45))),
                if (type != null) Padding(padding: const EdgeInsets.only(right: 5, top: 1), child: DutyShortBadge(type.short, size: 10)),
                Expanded(
                  child: Text(
                    l.text,
                    style: TextStyle(fontSize: 12.5, fontStyle: l.fallback ? FontStyle.italic : null, color: l.fallback ? c.onSurfaceVariant : null),
                  ),
                ),
              ]),
            ),
          ),
        );
    final tooltip = [if (cat != null) cat.name, ?type?.name, '${t.clock(e.startMinutes)} Uhr', if (l.fallback) 'ohne Thema'].join(' · ');
    if (!ctx.canEdit) return Tooltip(message: tooltip, child: chip());
    return Tooltip(
      message: tooltip,
      waitDuration: const Duration(milliseconds: 600),
      child: Draggable<Exercise>(
        data: e,
        feedback: Opacity(opacity: 0.9, child: SizedBox(width: 220, child: Material(elevation: 6, borderRadius: BorderRadius.circular(4), child: chip()))),
        childWhenDragging: Opacity(opacity: 0.35, child: chip()),
        child: MouseRegion(cursor: SystemMouseCursors.grab, child: chip()),
      ),
    );
  }
}

class _Legend extends StatelessWidget {
  const _Legend(this.cat);
  final DutyCatalog cat;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);
    return Wrap(spacing: 18, runSpacing: 6, children: [
      for (final c in cat.categories)
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Row(mainAxisSize: MainAxisSize.min, children: [
            Container(width: 12, height: 12, decoration: BoxDecoration(color: Color(c.color), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 5),
            Text(c.name, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w700)),
          ]),
          for (final ty in c.types)
            Row(mainAxisSize: MainAxisSize.min, children: [DutyShortBadge(ty.short, size: 10), const SizedBox(width: 4), Text(ty.name, style: muted)]),
        ]),
    ]);
  }
}
