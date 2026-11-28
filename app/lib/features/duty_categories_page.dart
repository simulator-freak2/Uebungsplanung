import 'package:material_ui/material_ui.dart';

import '../data/database.dart';
import '../data/duty_catalog.dart';
import '../ui/widgets.dart';

/// Einstellungen → Kategorien und Dienstarten des Dienstplans.
///
/// Ändern dürfen Administrator und TL / Wehrführer, alle anderen sehen die
/// Liste nur an.
class DutyCategoriesPage extends StatefulWidget {
  const DutyCategoriesPage({super.key});

  @override
  State<DutyCategoriesPage> createState() => _DutyCategoriesPageState();
}

class _DutyCategoriesPageState extends State<DutyCategoriesPage> {
  late final repo = AppScope.of(context);
  late final _catalog = repo.duty.watchCatalog();
  late final _exercises = repo.exercises.watchAll();

  Future<void> _addCategory() async {
    final name = await askText(context, title: 'Neue Kategorie', initial: '', confirm: 'Anlegen');
    if (name != null) await repo.duty.addCategory(name);
  }

  Future<void> _pickColor(DutyCategoryEntry c) async {
    final color = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Farbe für „${c.name}“'),
        content: Wrap(spacing: 10, runSpacing: 10, children: [
          for (final col in defaultCategoryColors)
            InkWell(
              onTap: () => Navigator.pop(ctx, col),
              borderRadius: BorderRadius.circular(20),
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: Color(col),
                  shape: BoxShape.circle,
                  border: col == c.color ? Border.all(color: Theme.of(ctx).colorScheme.onSurface, width: 3) : null,
                ),
              ),
            ),
        ]),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Abbrechen'))],
      ),
    );
    if (color != null) await repo.duty.updateCategory(c.id, color: color);
  }

  Future<void> _editType(String categoryId, DutyType? type) async {
    final r = await showDialog<(String, String)>(context: context, builder: (_) => _TypeDialog(type: type));
    if (r == null) return;
    if (type == null) {
      await repo.duty.addType(categoryId, r.$1, short: r.$2);
    } else {
      await repo.duty.updateType(type.id, name: r.$1, short: r.$2);
    }
  }

  /// Löschen. Werden Kategorie bzw. Dienstart noch verwendet, wird ein
  /// Ersatz gewählt, auf den die Übungen und Vorlagen wechseln.
  Future<void> _delete(DutyCatalog cat, DutyCategoryEntry c, DutyType? type) async {
    final used = await repo.duty.usages(categoryId: type == null ? c.id : null, typeId: type?.id);
    if (!mounted) return;
    final what = type == null ? 'Kategorie „${c.name}“' : 'Dienstart „${type.name}“';
    if (used.isEmpty) {
      if (await confirmDelete(context, type?.name ?? c.name, details: type == null ? 'Die Kategorie und ihre Dienstarten werden gelöscht.' : null)) {
        type == null ? await repo.duty.deleteCategory(c.id) : await repo.duty.deleteType(type.id);
      }
      return;
    }
    final options = [
      for (final k in cat.categories)
        if (type != null || k.id != c.id)
          for (final t in k.types)
            if (t.id != type?.id) (t.id, '${k.name} · ${t.name}'),
    ];
    if (options.isEmpty) {
      showMessage(context, '$what wird noch verwendet. Legt zuerst eine andere Kategorie an.');
      return;
    }
    final replacement = await showDialog<String>(
      context: context,
      builder: (_) => _ReplacementDialog(title: '$what löschen', count: used.length, options: options),
    );
    if (replacement == null) return;
    type == null
        ? await repo.duty.deleteCategory(c.id, replacementTypeId: replacement)
        : await repo.duty.deleteType(type.id, replacementTypeId: replacement);
    if (mounted) showMessage(context, '$what gelöscht, ${used.length} Einträge verschoben');
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = AppScope.sessionOf(context).canApprove;
    return Scaffold(
      appBar: AppBar(title: const Text('Kategorien und Dienstarten')),
      floatingActionButton: canEdit
          ? FloatingActionButton.extended(
              key: const Key('category-add'),
              heroTag: 'category-add',
              onPressed: _addCategory,
              icon: const Icon(Icons.add),
              label: const Text('Kategorie'),
            )
          : null,
      body: StreamView<DutyCatalog>(
        stream: _catalog,
        builder: (context, cat) => StreamBuilder<List<Exercise>>(
          stream: _exercises,
          builder: (context, ex) {
            final counts = <String, int>{};
            for (final e in ex.data ?? const <Exercise>[]) {
              final (c, t) = cat.resolve(e);
              if (c != null) counts[c.id] = (counts[c.id] ?? 0) + 1;
              if (t != null) counts[t.id] = (counts[t.id] ?? 0) + 1;
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 96),
              children: [
                Text(
                  'Jede Kategorie hat eigene Dienstarten. Die Farbe kennzeichnet die Kategorie im Dienstplan, '
                  'das Kürzel die Dienstart. Die Reihenfolge gilt auch für Legende und Export.'
                  '${canEdit ? '' : '\nÄndern dürfen nur Administrator und TL / Wehrführer.'}',
                  style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                if (cat.isEmpty) const EmptyHint(icon: Icons.category_outlined, text: 'Noch keine Kategorien.'),
                for (var i = 0; i < cat.categories.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: _categoryCard(cat, cat.categories[i], i, counts, canEdit),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _categoryCard(DutyCatalog cat, DutyCategoryEntry c, int index, Map<String, int> counts, bool canEdit) {
    final muted = TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant, fontSize: 12);
    return Card(
      key: ValueKey('category-${c.id}'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Tooltip(
              message: canEdit ? 'Farbe ändern' : '',
              child: InkWell(
                onTap: canEdit ? () => _pickColor(c) : null,
                borderRadius: BorderRadius.circular(6),
                child: Container(width: 28, height: 28, decoration: BoxDecoration(color: Color(c.color), borderRadius: BorderRadius.circular(6))),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(c.name, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
            Text('${counts[c.id] ?? 0} Termine', style: muted),
            if (canEdit) ...[
              IconButton(
                tooltip: 'Umbenennen',
                icon: const Icon(Icons.edit_outlined),
                onPressed: () async {
                  final n = await askText(context, title: 'Kategorie umbenennen', initial: c.name);
                  if (n != null) await repo.duty.updateCategory(c.id, name: n);
                },
              ),
              IconButton(tooltip: 'Nach oben', icon: const Icon(Icons.arrow_upward), onPressed: index == 0 ? null : () => repo.duty.moveCategory(c.id, -1)),
              IconButton(
                tooltip: 'Nach unten',
                icon: const Icon(Icons.arrow_downward),
                onPressed: index == cat.categories.length - 1 ? null : () => repo.duty.moveCategory(c.id, 1),
              ),
              IconButton(tooltip: 'Kategorie löschen', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(cat, c, null)),
            ],
          ]),
          const Divider(),
          for (final t in c.types)
            ListTile(
              dense: true,
              contentPadding: const EdgeInsets.only(left: 4),
              leading: DutyShortBadge(t.short),
              title: Text(t.name),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text('${counts[t.id] ?? 0} Termine', style: muted),
                if (canEdit) ...[
                  IconButton(tooltip: 'Bearbeiten', icon: const Icon(Icons.edit_outlined, size: 20), onPressed: () => _editType(c.id, t)),
                  IconButton(
                    tooltip: c.types.length < 2 ? 'Jede Kategorie braucht mindestens eine Dienstart' : 'Dienstart löschen',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: c.types.length < 2 ? null : () => _delete(cat, c, t),
                  ),
                ],
              ]),
            ),
          if (canEdit)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(onPressed: () => _editType(c.id, null), icon: const Icon(Icons.add), label: const Text('Dienstart')),
            ),
        ]),
      ),
    );
  }
}

/// Kürzel der Dienstart (z. B. „P“) als kleines Kästchen.
class DutyShortBadge extends StatelessWidget {
  const DutyShortBadge(this.short, {super.key, this.size = 11});
  final String short;
  final double size;

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(color: c.surface, border: Border.all(color: c.outlineVariant), borderRadius: BorderRadius.circular(3)),
      child: Text(short.isEmpty ? '–' : short, style: TextStyle(fontSize: size, fontWeight: FontWeight.w700, height: 1.2)),
    );
  }
}

class _TypeDialog extends StatefulWidget {
  const _TypeDialog({this.type});
  final DutyType? type;

  @override
  State<_TypeDialog> createState() => _TypeDialogState();
}

class _TypeDialogState extends State<_TypeDialog> {
  late final _name = TextEditingController(text: widget.type?.name);
  late final _short = TextEditingController(text: widget.type?.short);

  bool get _valid => _name.text.trim().isNotEmpty;

  void _submit() {
    if (!_valid) return;
    final short = _short.text.trim().isEmpty ? _name.text.trim().substring(0, 1) : _short.text.trim();
    Navigator.pop(context, (_name.text.trim(), short));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.type == null ? 'Neue Dienstart' : 'Dienstart bearbeiten'),
        content: SizedBox(
          width: 400,
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: TextField(
                key: const Key('type-name'),
                controller: _name,
                autofocus: true,
                decoration: const InputDecoration(labelText: 'Name', hintText: 'z. B. Praxis'),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 90,
              child: TextField(
                key: const Key('type-short'),
                controller: _short,
                maxLength: 3,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(labelText: 'Kürzel', hintText: 'P'),
                onSubmitted: (_) => _submit(),
              ),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
          FilledButton(onPressed: _valid ? _submit : null, child: Text(widget.type == null ? 'Anlegen' : 'Speichern')),
        ],
      );
}

class _ReplacementDialog extends StatefulWidget {
  const _ReplacementDialog({required this.title, required this.count, required this.options});
  final String title;
  final int count;
  final List<(String, String)> options;

  @override
  State<_ReplacementDialog> createState() => _ReplacementDialogState();
}

class _ReplacementDialogState extends State<_ReplacementDialog> {
  late String _selected = widget.options.first.$1;

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('${widget.count} Übungen und Vorlagen verwenden sie. Wohin sollen sie verschoben werden?'),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              key: const Key('replacement'),
              initialValue: _selected,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Neue Kategorie · Dienstart'),
              items: [for (final (id, label) in widget.options) DropdownMenuItem(value: id, child: Text(label, overflow: TextOverflow.ellipsis))],
              onChanged: (v) => setState(() => _selected = v!),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Abbrechen')),
          FilledButton(key: const Key('replacement-ok'), onPressed: () => Navigator.pop(context, _selected), child: const Text('Verschieben und löschen')),
        ],
      );
}
