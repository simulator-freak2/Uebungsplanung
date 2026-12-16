import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:uebungsplaner/data/database.dart';
import 'package:uebungsplaner/data/duty_catalog.dart';
import 'package:uebungsplaner/data/exercise_repository.dart';
import 'package:uebungsplaner/data/profile.dart';
import 'package:uebungsplaner/data/repositories.dart';
import 'package:uebungsplaner/features/duty_export_dialog.dart';
import 'package:uebungsplaner/pdf/alarm_pdf.dart';
import 'package:uebungsplaner/pdf/duty_plan_pdf.dart';
import 'package:uebungsplaner/util/ical.dart';

OrgProfile profile(String id) => OrgProfile.fromJson(jsonDecode(File('assets/profile/$id.json').readAsStringSync()) as Map<String, dynamic>);

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Repositories repo;
  setUp(() => repo = Repositories(AppDatabase(NativeDatabase.memory())));
  tearDown(() => repo.db.close());

  Future<String> ex(String title, {String? cat, String? type, String? topic, DateTime? date, int start = 19 * 60, int? end}) => repo.exercises.create(ExerciseInput(
        title: title,
        date: date ?? DateTime(2027, 3, 9),
        startMinutes: start,
        endMinutes: end,
        topic: topic,
        categoryId: cat,
        dutyTypeId: type,
      ));

  Future<Exercise> get(String id) async => (await repo.exercises.detail(id))!.exercise;

  test('Wechsel auf Version 6: alte feste Kategorien werden übernommen', () async {
    final dir = Directory.systemTemp.createTempSync('uebungsplaner');
    final file = File('${dir.path}/db.sqlite');
    // Datenbank in Version 6 anlegen und auf den Stand von Version 5 zurückbauen
    var db = AppDatabase(NativeDatabase(file));
    final r = Repositories(db);
    await r.settings.set(SettingsRepository.profileId, 'dlrg');
    for (final (title, cat) in [('Bootsdienst', 'praxis'), ('Funk', 'theorie'), ('Großübung', 'sonderdienst'), ('Jugend', 'jugend')]) {
      final id = await r.exercises.create(ExerciseInput(title: title, date: DateTime(2027, 5, 1), startMinutes: 1140));
      await db.customStatement('UPDATE exercises SET category = ? WHERE id = ?', [cat, id]);
    }
    await db.close();
    final raw = sql.sqlite3.open(file.path);
    raw.execute('DROP TABLE duty_categories');
    raw.execute('DROP TABLE duty_types');
    raw.execute('ALTER TABLE exercises DROP COLUMN category_id');
    raw.execute('ALTER TABLE exercises DROP COLUMN duty_type_id');
    raw.execute('PRAGMA user_version = 5');
    raw.close();

    db = AppDatabase(NativeDatabase(file));
    final repo2 = Repositories(db);
    final cat = await repo2.duty.catalog();
    expect(cat.categories.map((c) => c.name), ['Übungsdienst', 'DLRG-Jugend']);
    final names = {
      for (final e in await repo2.exercises.watchAll().first) e.title: [cat.resolve(e).$1?.name, cat.resolve(e).$2?.name].join(' · '),
    };
    expect(names, {
      'Bootsdienst': 'Übungsdienst · Praxis',
      'Funk': 'Übungsdienst · Theorie',
      'Großübung': 'Übungsdienst · Sonderdienst / Gemeinsame Übung',
      'Jugend': 'DLRG-Jugend · Praxis',
    });
    await db.close();
    dir.deleteSync(recursive: true);
  });

  test('Profile bringen Vorgaben mit; erneutes Einspielen holt Gelöschtes nicht zurück', () async {
    for (final id in OrgProfile.available.keys) {
      final p = profile(id);
      expect(p.dutyCategories.first.id, 'uebungsdienst', reason: id);
      expect(p.dutyCategories.any((c) => c.id == 'jugend'), isTrue, reason: id);
      for (final c in p.dutyCategories) {
        expect(c.types, isNotEmpty, reason: '$id ${c.name}');
      }
    }
    final dlrg = profile('dlrg');
    await dlrg.applyTo(repo);
    var cat = await repo.duty.catalog();
    expect(cat.categories.map((c) => c.name), ['Einsatzausbildung', 'Wachdienst', 'Schwimmtraining', 'DLRG-Jugend']);
    expect(cat.category('wachdienst')!.types.map((t) => t.short), ['W', 'E']);

    await repo.duty.deleteCategory('wachdienst');
    await repo.duty.updateCategory('uebungsdienst', name: 'Ausbildung');
    await dlrg.applyTo(repo);
    cat = await repo.duty.catalog();
    expect(cat.categories.map((c) => c.name), ['Ausbildung', 'Schwimmtraining', 'DLRG-Jugend']);
  });

  test('Kategorien bearbeiten, sortieren und mit Ersatz löschen', () async {
    await repo.duty.applyDefaults(legacyCategoryDefs('feuerwehr'));
    final as = await repo.duty.addCategory('Atemschutz', firstType: 'Belastungsübung');
    var cat = await repo.duty.catalog();
    final belastung = cat.category(as)!.types.single;
    expect(belastung.short, 'B');
    expect(cat.category(as)!.color, isNot(cat.category('uebungsdienst')!.color), reason: 'freie Farbe');
    final unterweisung = await repo.duty.addType(as, 'Unterweisung', short: 'u');
    await repo.duty.moveCategory(as, -2);
    cat = await repo.duty.catalog();
    expect(cat.categories.map((c) => c.name), ['Atemschutz', 'Übungsdienst', 'Jugendfeuerwehr']);
    expect(cat.type(unterweisung)!.short, 'U');

    final a = await ex('Strecke', cat: as, type: belastung.id);
    final b = await ex('Unterweisung', cat: as, type: unterweisung);
    expect((await repo.duty.usages(categoryId: as)).length, 2);

    // Dienstart löschen: Übungen wechseln auf den Ersatz
    await repo.duty.deleteType(unterweisung, replacementTypeId: 'uebungsdienst-theorie');
    expect(((await get(b)).categoryId, (await get(b)).dutyTypeId), ('uebungsdienst', 'uebungsdienst-theorie'));

    // Kategorie löschen: auch ihre Dienstarten verschwinden
    await repo.duty.deleteCategory(as, replacementTypeId: 'uebungsdienst-praxis');
    cat = await repo.duty.catalog();
    expect(cat.category(as), isNull);
    expect(cat.type(belastung.id), isNull);
    expect(cat.resolve(await get(a)).$2?.name, 'Praxis');
  });

  test('Ohne Zuordnung gilt der alte Wert; Verschieben behält Uhrzeit und Freigabe', () async {
    await repo.duty.applyDefaults(legacyCategoryDefs('feuerwehr'));
    final id = await ex('Alt');
    await repo.db.customStatement("UPDATE exercises SET category = 'jugend' WHERE id = ?", [id]);
    var e = await get(id);
    final cat = await repo.duty.catalog();
    expect(cat.resolve(e).$1?.name, 'Jugendfeuerwehr');
    expect(cat.keyOf(e), 'jugend-praxis');

    await repo.exercises.setStatus(id, ExerciseStatus.approved, approvedBy: 'Wehrführer');
    await repo.exercises.moveTo(id, DateTime(2027, 3, 17, 15));
    e = await get(id);
    expect(e.date, DateTime(2027, 3, 17));
    expect(e.startMinutes, 19 * 60);
    expect(e.status, ExerciseStatus.approved);
  });

  test('Anzeige: Titel, Thema, Titel – Thema', () async {
    final a = await get(await ex('THL: VU', topic: 'Technische Hilfeleistung'));
    final b = await get(await ex('Tag der offenen Tür'));
    expect(dutyLabel(a, DutyLabel.title).text, 'THL: VU');
    expect(dutyLabel(a, DutyLabel.topic).text, 'Technische Hilfeleistung');
    expect(dutyLabel(a, DutyLabel.combined).text, 'THL: VU – Technische Hilfeleistung');
    expect(dutyLabel(b, DutyLabel.topic), (text: 'Tag der offenen Tür', fallback: true));
    expect(dutyLabel(b, DutyLabel.combined).text, 'Tag der offenen Tür');
    expect(DutyLabel.parse('kombi'), DutyLabel.combined);
    expect(DutyLabel.parse(null), DutyLabel.title);
  });

  test('Export: Auswahl nach Kategorie und Dienstart, iCal und PDF', () async {
    await repo.duty.applyDefaults(legacyCategoryDefs('feuerwehr'));
    await ex('Funk; analog, digital', cat: 'uebungsdienst', type: 'uebungsdienst-theorie', topic: 'Sprechfunk');
    await ex('Brandeinsatz', cat: 'uebungsdienst', type: 'uebungsdienst-praxis', date: DateTime(2027, 7, 1), start: 23 * 60, end: 60);
    await ex('Zeltlager', cat: 'jugend', type: 'jugend-sonderdienst');
    await ex('Ohne alles');
    await repo.db.customStatement("UPDATE exercises SET category = 'unbekannt' WHERE title = 'Ohne alles'");
    final all = await repo.exercises.watchAll().first;
    final cat = await repo.duty.catalog();

    // Plan blendet Jugend aus → Export startet ohne Jugend
    final sel = DutyExportSelection.fromHidden(cat, {'jugend'});
    expect(sel.apply(all).map((e) => e.title), containsAll(['Funk; analog, digital', 'Brandeinsatz', 'Ohne alles']));
    sel.keys.remove('uebungsdienst-theorie');
    sel.keys.remove(DutyCatalog.noneKey);
    expect(sel.apply(all).map((e) => e.title), ['Brandeinsatz']);

    final ics = buildIcal(exercises: all, catalog: cat, label: DutyLabel.combined, organisation: 'FF Musterstadt', now: DateTime.utc(2026, 11, 28, 12));
    expect(ics, startsWith('BEGIN:VCALENDAR\r\n'));
    expect(ics, contains(r'SUMMARY:Funk\; analog\, digital – Sprechfunk'));
    expect(ics, contains('CATEGORIES:Übungsdienst,Theorie'));
    expect(ics, contains('DTSTART;TZID=Europe/Berlin:20270701T230000'));
    expect(ics, contains('DTEND;TZID=Europe/Berlin:20270702T010000'), reason: 'über Mitternacht');
    expect(ics, contains('DTEND;TZID=Europe/Berlin:20270309T210000'), reason: 'ohne Ende: zwei Stunden');
    expect('BEGIN:VEVENT'.allMatches(ics).length, 4);
    for (final line in ics.split('\r\n')) {
      expect(utf8.encode(line).length, lessThanOrEqualTo(75), reason: line);
    }

    final fonts = PdfFonts(
      pw.Font.ttf((await File('assets/fonts/DejaVuSans.ttf').readAsBytes()).buffer.asByteData()),
      pw.Font.ttf((await File('assets/fonts/DejaVuSans-Bold.ttf').readAsBytes()).buffer.asByteData()),
    );
    for (final perCategory in [false, true]) {
      final bytes = await buildDutyPlanPdf(
        exercises: all,
        catalog: cat,
        title: 'Dienstplan 2027',
        organisation: 'FF Musterstadt',
        label: DutyLabel.topic,
        perCategory: perCategory,
        typeColumn: perCategory,
        fonts: fonts,
      );
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    }
  });

  test('Vorlagen: Kategorie über den Namen finden', () async {
    await repo.duty.applyDefaults(legacyCategoryDefs('thw'));
    expect(await repo.duty.findByName('praxis', null), ('uebungsdienst', 'uebungsdienst-praxis'), reason: 'alte Vorlagendatei');
    expect(await repo.duty.findByName('thw-jugend', 'THEORIE'), ('jugend', 'jugend-theorie'));
    expect(await repo.duty.findByName('Atemschutz', 'Belastung'), (null, null));
    final (c, t) = await repo.duty.findByName('Atemschutz', 'Belastung', create: true);
    expect((await repo.duty.catalog()).type(t)?.categoryId, c);
  });
}
