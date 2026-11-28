import 'package:drift/drift.dart';

import 'database.dart';

/// Kategorien und Dienstarten des Dienstplans.
///
/// Jede Organisation legt ihre Kategorien selbst fest (Einstellungen →
/// Kategorien und Dienstarten). Das Organisationsprofil bringt nur eine
/// Vorgabe mit. Die Vorgaben haben feste IDs, damit mehrere Geräte beim
/// Einrichten dieselben Datensätze anlegen und der Abgleich keine Dubletten
/// erzeugt.

// ---------------------------------------------------------------------------
// Vorgaben und Übernahme alter Daten
// ---------------------------------------------------------------------------

class DutyTypeDef {
  const DutyTypeDef(this.id, this.name, this.short);
  final String id;
  final String name;
  final String short;
}

class DutyCategoryDef {
  const DutyCategoryDef(this.id, this.name, this.color, this.types);
  final String id;
  final String name;
  final int color;
  final List<DutyTypeDef> types;

  /// Aus dem Organisationsprofil (`dienstkategorien`).
  factory DutyCategoryDef.fromJson(Map<String, dynamic> j) {
    final id = j['id'] as String;
    return DutyCategoryDef(
      id,
      j['name'] as String,
      parseColor(j['farbe'] as String?) ?? defaultCategoryColors.first,
      [
        for (final t in j['dienstarten'] as List)
          DutyTypeDef('$id-${t['id']}', t['name'] as String, (t['kuerzel'] as String?) ?? (t['name'] as String).substring(0, 1).toUpperCase()),
      ],
    );
  }
}

/// „#C8102E“ → 0xFFC8102E
int? parseColor(String? hex) {
  if (hex == null) return null;
  final h = hex.replaceFirst('#', '');
  final v = int.tryParse(h, radix: 16);
  if (v == null) return null;
  return h.length <= 6 ? 0xFF000000 | v : v;
}

/// Farbauswahl in den Einstellungen.
const defaultCategoryColors = [
  0xFFC8102E, // Rot
  0xFF2E7DB5, // Blau
  0xFFE0A800, // Gelb
  0xFF5B8C3A, // Grün
  0xFFD9730D, // Orange
  0xFF7B4FA0, // Violett
  0xFF2E9E8F, // Türkis
  0xFF8A7F7B, // Grau
  0xFF8B5A2B, // Braun
  0xFF1B3A5C, // Dunkelblau
  0xFFC2185B, // Magenta
  0xFF3E3E3E, // Anthrazit
];

/// Feste IDs der Kategorien, in die die alten Werte übernommen werden.
const legacyCategoryIds = {
  'praxis': ('uebungsdienst', 'uebungsdienst-praxis'),
  'theorie': ('uebungsdienst', 'uebungsdienst-theorie'),
  'sonderdienst': ('uebungsdienst', 'uebungsdienst-sonderdienst'),
  'jugend': ('jugend', 'jugend-praxis'),
};

/// Name der Jugendkategorie je Organisationsprofil.
const _youthNames = {
  'feuerwehr': 'Jugendfeuerwehr',
  'dlrg': 'DLRG-Jugend',
  'thw': 'THW-Jugend',
  'drk': 'Jugendrotkreuz',
  'wasserwacht': 'Wasserwacht-Jugend',
};

/// Kategorien, die beim Wechsel auf Version 6 angelegt werden. Sie decken
/// die bisherigen festen Werte ab und haben dieselben IDs wie die Vorgaben
/// der Organisationsprofile.
List<DutyCategoryDef> legacyCategoryDefs(String? profileId) => [
      const DutyCategoryDef('uebungsdienst', 'Übungsdienst', 0xFFC8102E, [
        DutyTypeDef('uebungsdienst-praxis', 'Praxis', 'P'),
        DutyTypeDef('uebungsdienst-theorie', 'Theorie', 'T'),
        DutyTypeDef('uebungsdienst-sonderdienst', 'Sonderdienst / Gemeinsame Übung', 'S'),
      ]),
      DutyCategoryDef('jugend', _youthNames[profileId] ?? 'Jugend', 0xFF2E7DB5, const [
        DutyTypeDef('jugend-praxis', 'Praxis', 'P'),
        DutyTypeDef('jugend-theorie', 'Theorie', 'T'),
        DutyTypeDef('jugend-sonderdienst', 'Sonderdienst / Ausflug', 'S'),
      ]),
    ];

/// Legt Kategorien und Dienstarten an, die es noch nicht gibt. Auch
/// gelöschte Einträge (nur markiert) bleiben gelöscht.
///
/// Die Vorgaben tragen einen alten Änderungszeitpunkt: Jedes Gerät legt sie
/// mit denselben IDs selbst an, und beim Abgleich gewinnt immer eine echte
/// Änderung (z. B. Umbenennung) vom Server.
Future<void> insertCategoryDefs(AppDatabase db, List<DutyCategoryDef> defs) async {
  final now = DateTime.utc(2000);
  final catStart = await _nextOrder(db, 'duty_categories', null);
  for (var i = 0; i < defs.length; i++) {
    final c = defs[i];
    await db.into(db.dutyCategories).insert(
          DutyCategoriesCompanion.insert(id: Value(c.id), name: c.name, color: Value(c.color), sortOrder: Value(catStart + i), updatedAt: Value(now)),
          mode: InsertMode.insertOrIgnore,
        );
    for (var j = 0; j < c.types.length; j++) {
      final t = c.types[j];
      await db.into(db.dutyTypes).insert(
            DutyTypesCompanion.insert(id: Value(t.id), categoryId: c.id, name: t.name, short: Value(t.short), sortOrder: Value(j), updatedAt: Value(now)),
            mode: InsertMode.insertOrIgnore,
          );
    }
  }
}

Future<int> _nextOrder(AppDatabase db, String table, String? categoryId) async {
  final r = await db.customSelect(
    'SELECT COALESCE(MAX(sort_order) + 1, 0) AS n FROM "$table"${categoryId == null ? '' : ' WHERE category_id = ?'}',
    variables: [if (categoryId != null) Variable.withString(categoryId)],
  ).getSingle();
  return r.read<int>('n');
}

/// Wechsel auf Schema-Version 6: Kategorien anlegen und die alten festen
/// Werte der Übungen zuordnen.
Future<void> migrateLegacyCategories(AppDatabase db) async {
  final profile = (await db.customSelect("SELECT value FROM settings WHERE key = 'profile_id'").getSingleOrNull())?.read<String>('value');
  await insertCategoryDefs(db, legacyCategoryDefs(profile));
  for (final e in legacyCategoryIds.entries) {
    await db.customUpdate(
      'UPDATE exercises SET category_id = ?, duty_type_id = ? WHERE category = ? AND category_id IS NULL',
      variables: [Variable.withString(e.value.$1), Variable.withString(e.value.$2), Variable.withString(e.key)],
      updates: {db.exercises},
    );
  }
}

// ---------------------------------------------------------------------------
// Katalog (zum Anzeigen)
// ---------------------------------------------------------------------------

class DutyCategoryEntry {
  DutyCategoryEntry(this.category, this.types);
  final DutyCategory category;
  final List<DutyType> types;

  String get id => category.id;
  String get name => category.name;
  int get color => category.color;
}

/// Alle aktiven Kategorien mit ihren Dienstarten, sortiert.
class DutyCatalog {
  DutyCatalog(this.categories)
      : _cats = {for (final c in categories) c.id: c},
        _types = {for (final c in categories) for (final t in c.types) t.id: t};

  static final empty = DutyCatalog(const []);

  final List<DutyCategoryEntry> categories;
  final Map<String, DutyCategoryEntry> _cats;
  final Map<String, DutyType> _types;

  bool get isEmpty => categories.isEmpty;
  DutyCategoryEntry? category(String? id) => id == null ? null : _cats[id];
  DutyType? type(String? id) => id == null ? null : _types[id];

  /// Kategorie und Dienstart einer Übung. Fehlt die Zuordnung (z. B. Daten
  /// eines älteren Geräts), gilt der alte feste Wert.
  (DutyCategoryEntry?, DutyType?) resolve(Exercise e) {
    var catId = e.categoryId, typeId = e.dutyTypeId;
    if (catId == null) {
      final legacy = legacyCategoryIds[e.category];
      catId = legacy?.$1;
      typeId = legacy?.$2;
    }
    final c = category(catId);
    final t = type(typeId);
    return (c, t != null && t.categoryId == c?.id ? t : null);
  }

  /// Schlüssel für Filter: ID der Dienstart, `<Kategorie>:` ohne Dienstart,
  /// [noneKey] ohne Kategorie.
  String keyOf(Exercise e) {
    final (c, t) = resolve(e);
    if (c == null) return noneKey;
    return t?.id ?? '${c.id}:';
  }

  static const noneKey = '';
}

// ---------------------------------------------------------------------------
// Anzeige: Titel, Thema oder Titel – Thema
// ---------------------------------------------------------------------------

enum DutyLabel {
  title('titel', 'Titel'),
  topic('thema', 'Thema'),
  combined('kombi', 'Titel – Thema');

  const DutyLabel(this.key, this.label);
  final String key;
  final String label;

  static DutyLabel parse(String? key) => values.firstWhere((v) => v.key == key, orElse: () => title);
}

/// Text eines Termins. `fallback` ist gesetzt, wenn „Thema“ gewählt ist,
/// die Übung aber kein Thema hat (dann erscheint der Titel).
({String text, bool fallback}) dutyLabel(Exercise e, DutyLabel mode) {
  final topic = e.topic?.trim() ?? '';
  return switch (mode) {
    DutyLabel.title => (text: e.title, fallback: false),
    DutyLabel.topic => topic.isEmpty ? (text: e.title, fallback: true) : (text: topic, fallback: false),
    DutyLabel.combined => (text: topic.isEmpty ? e.title : '${e.title} – $topic', fallback: false),
  };
}

// ---------------------------------------------------------------------------
// Bearbeiten
// ---------------------------------------------------------------------------

class DutyRepository {
  DutyRepository(this.db);
  final AppDatabase db;

  Stream<DutyCatalog> watchCatalog() => db
      // Eigenes SQL: Drift fasst gleichlautende Abfragen zusammen (siehe
      // `ExerciseRepository.watchDetail`, das ebenfalls `SELECT 1` nutzt).
      .customSelect("SELECT 'dienstkatalog'", readsFrom: {db.dutyCategories, db.dutyTypes})
      .watch()
      .asyncMap((_) => catalog());

  Future<DutyCatalog> catalog() async {
    final cats = await (db.select(db.dutyCategories)
          ..where((t) => t.deleted.equals(false))
          ..orderBy([(t) => OrderingTerm(expression: t.sortOrder), (t) => OrderingTerm(expression: t.name)]))
        .get();
    final types = await (db.select(db.dutyTypes)
          ..where((t) => t.deleted.equals(false))
          ..orderBy([(t) => OrderingTerm(expression: t.sortOrder), (t) => OrderingTerm(expression: t.name)]))
        .get();
    return DutyCatalog([
      for (final c in cats) DutyCategoryEntry(c, [for (final t in types) if (t.categoryId == c.id) t]),
    ]);
  }

  Future<void> applyDefaults(List<DutyCategoryDef> defs) => db.transaction(() => insertCategoryDefs(db, defs));

  Value<DateTime> get _now => Value(AppDatabase.now());

  /// Neue Kategorie mit einer ersten Dienstart.
  Future<String> addCategory(String name, {int? color, String firstType = 'Praxis'}) => db.transaction(() async {
        final cat = await catalog();
        final used = cat.categories.map((c) => c.color).toSet();
        final row = await db.into(db.dutyCategories).insertReturning(DutyCategoriesCompanion.insert(
              name: name.trim(),
              color: Value(color ?? defaultCategoryColors.firstWhere((c) => !used.contains(c), orElse: () => defaultCategoryColors.first)),
              sortOrder: Value(await _nextOrder(db, 'duty_categories', null)),
            ));
        await addType(row.id, firstType);
        return row.id;
      });

  Future<void> updateCategory(String id, {String? name, int? color}) =>
      (db.update(db.dutyCategories)..where((t) => t.id.equals(id))).write(DutyCategoriesCompanion(
        name: name == null ? const Value.absent() : Value(name.trim()),
        color: color == null ? const Value.absent() : Value(color),
        updatedAt: _now,
      ));

  /// Verschiebt eine Kategorie um [delta] Plätze.
  Future<void> moveCategory(String id, int delta) => db.transaction(() async {
        final list = (await catalog()).categories.map((c) => c.id).toList();
        final i = list.indexOf(id), j = i + delta;
        if (i < 0 || j < 0 || j >= list.length) return;
        list.insert(j, list.removeAt(i));
        for (var k = 0; k < list.length; k++) {
          await (db.update(db.dutyCategories)..where((t) => t.id.equals(list[k]))).write(DutyCategoriesCompanion(sortOrder: Value(k), updatedAt: _now));
        }
      });

  Future<String> addType(String categoryId, String name, {String? short}) async {
    final row = await db.into(db.dutyTypes).insertReturning(DutyTypesCompanion.insert(
          categoryId: categoryId,
          name: name.trim(),
          short: Value((short ?? name.trim().characters1).toUpperCase()),
          sortOrder: Value(await _nextOrder(db, 'duty_types', categoryId)),
        ));
    return row.id;
  }

  Future<void> updateType(String id, {String? name, String? short}) =>
      (db.update(db.dutyTypes)..where((t) => t.id.equals(id))).write(DutyTypesCompanion(
        name: name == null ? const Value.absent() : Value(name.trim()),
        short: short == null ? const Value.absent() : Value(short.trim().toUpperCase()),
        updatedAt: _now,
      ));

  /// Übungen und Vorlagen, die eine Kategorie bzw. Dienstart verwenden.
  Future<List<Exercise>> usages({String? categoryId, String? typeId}) async {
    final cat = await catalog();
    final all = await (db.select(db.exercises)..where((t) => t.deleted.equals(false))).get();
    return [
      for (final e in all)
        if (_matches(cat.resolve(e), categoryId, typeId)) e,
    ];
  }

  static bool _matches((DutyCategoryEntry?, DutyType?) r, String? categoryId, String? typeId) =>
      typeId != null ? r.$2?.id == typeId : r.$1?.id == categoryId;

  /// Verschiebt die Übungen auf [replacementTypeId] und löscht die
  /// Dienstart bzw. die ganze Kategorie (mit allen Dienstarten).
  Future<void> _reassign(List<Exercise> list, String? replacementTypeId) async {
    if (list.isEmpty) return;
    String? catId;
    if (replacementTypeId != null) {
      catId = (await (db.select(db.dutyTypes)..where((t) => t.id.equals(replacementTypeId))).getSingle()).categoryId;
    }
    for (final e in list) {
      await (db.update(db.exercises)..where((t) => t.id.equals(e.id)))
          .write(ExercisesCompanion(categoryId: Value(catId), dutyTypeId: Value(replacementTypeId), updatedAt: _now));
    }
  }

  Future<void> deleteType(String id, {String? replacementTypeId}) => db.transaction(() async {
        await _reassign(await usages(typeId: id), replacementTypeId);
        await (db.update(db.dutyTypes)..where((t) => t.id.equals(id))).write(DutyTypesCompanion(deleted: const Value(true), updatedAt: _now));
      });

  Future<void> deleteCategory(String id, {String? replacementTypeId}) => db.transaction(() async {
        await _reassign(await usages(categoryId: id), replacementTypeId);
        await (db.update(db.dutyTypes)..where((t) => t.categoryId.equals(id))).write(DutyTypesCompanion(deleted: const Value(true), updatedAt: _now));
        await (db.update(db.dutyCategories)..where((t) => t.id.equals(id))).write(DutyCategoriesCompanion(deleted: const Value(true), updatedAt: _now));
      });

  /// Sucht Kategorie und Dienstart über den Namen (z. B. beim Import einer
  /// Vorlage). Mit [create] wird Fehlendes angelegt.
  Future<(String?, String?)> findByName(String? category, String? type, {bool create = false}) async {
    if (category == null || category.trim().isEmpty) return (null, null);
    final cat = await catalog();
    final legacy = legacyCategoryIds[category];
    if (legacy != null && type == null) {
      final c = cat.category(legacy.$1);
      if (c != null) return (c.id, cat.type(legacy.$2)?.id ?? c.types.firstOrNull?.id);
    }
    String norm(String s) => s.trim().toLowerCase();
    var c = cat.categories.where((c) => norm(c.name) == norm(category)).firstOrNull;
    if (c == null) {
      if (!create) return (null, null);
      final id = await addCategory(category, firstType: type ?? 'Praxis');
      c = (await catalog()).category(id)!;
    }
    if (type == null || type.trim().isEmpty) return (c.id, c.types.firstOrNull?.id);
    final t = c.types.where((t) => norm(t.name) == norm(type)).firstOrNull;
    if (t != null) return (c.id, t.id);
    if (!create) return (c.id, c.types.firstOrNull?.id);
    return (c.id, await addType(c.id, type));
  }
}

extension on String {
  String get characters1 => isEmpty ? '' : substring(0, 1);
}
