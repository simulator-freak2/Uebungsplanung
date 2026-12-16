import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';

import 'package:uuid/uuid.dart';

import 'data_location.dart';
import 'duty_catalog.dart';
import 'lead_functions.dart';

part 'database.g.dart';

const _uuid = Uuid();

/// Gemeinsame Spalten für alle abgleichbaren Datensätze.
///
/// Jeder Datensatz hat eine weltweit eindeutige ID, einen Änderungszeitpunkt
/// und wird beim Löschen nur markiert. So kann später ein Server die Daten
/// zwischen mehreren Geräten abgleichen („letzte Änderung gilt“).
mixin SyncColumns on Table {
  TextColumn get id => text().clientDefault(() => _uuid.v4())();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now().toUtc())();
  BoolColumn get deleted => boolean().withDefault(const Constant(false))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Einfache Schlüssel/Wert-Einstellungen (Organisationsname, Profil …).
class Settings extends Table {
  TextColumn get key => text()();
  TextColumn get value => text()();

  @override
  Set<Column<Object>> get primaryKey => {key};
}

class Qualifications extends Table with SyncColumns {
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class Persons extends Table with SyncColumns {
  TextColumn get lastName => text()();
  TextColumn get firstName => text().withDefault(const Constant(''))();
  TextColumn get personnelNo => text().nullable()();
  BoolColumn get youth => boolean().withDefault(const Constant(false))();
}

class PersonQualifications extends Table with SyncColumns {
  TextColumn get personId => text()();
  TextColumn get qualificationId => text()();
}

class Vehicles extends Table with SyncColumns {
  TextColumn get name => text()();
  TextColumn get type => text().nullable()();

  /// `fahrzeug`, `boot` oder `anhaenger`.
  TextColumn get kind => text().withDefault(const Constant('fahrzeug'))();
  /// Haupt-Funkrufname (der erste aus [callSigns]); für Anzeigen und den
  /// Abgleich mit Materialkompass.
  TextColumn get callSign => text().nullable()();

  /// ab Schema-Version 6: alle Funkrufnamen als JSON-Liste von
  /// {"netz", "rufname", "bezeichnung"} (siehe `VehicleCallSign`).
  TextColumn get callSigns => text().withDefault(const Constant('[]'))();

  /// `einsatzbereit`, `bedingt_einsatzbereit`, `ausser_dienst`, `werkstatt`.
  TextColumn get status =>
      text().withDefault(const Constant('einsatzbereit'))();

  /// ID des Fahrzeugs in Materialkompass (später).
  TextColumn get externalId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Funktion auf einem Fahrzeug – oder, wenn [vehicleId] leer ist, eine
/// fahrzeugunabhängige Führungs- bzw. Sonderfunktion (z. B. Einsatzleiter).
class CrewFunctions extends Table with SyncColumns {
  TextColumn get vehicleId => text().nullable()();
  TextColumn get name => text()();
  TextColumn get requiredQualificationId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class CrewPatterns extends Table with SyncColumns {
  TextColumn get vehicleId => text()();
  TextColumn get name => text()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

class CrewPatternFunctions extends Table with SyncColumns {
  TextColumn get patternId => text()();
  TextColumn get functionId => text()();
}

/// Alarmstichwort aus der zentralen Stichwortdatenbank.
class Keywords extends Table with SyncColumns {
  TextColumn get code => text()();
  TextColumn get category => text().nullable()();
  TextColumn get description => text().nullable()();

  /// Einsatzmittel laut Alarm- und Ausrückeordnung (AAO), Freitext.
  TextColumn get resources => text().nullable()();
  BoolColumn get specialRights => boolean().withDefault(const Constant(true))();
}

// ---------------------------------------------------------------------------
// Übungen (ab Schema-Version 2)
// ---------------------------------------------------------------------------

class Exercises extends Table with SyncColumns {
  TextColumn get title => text()();
  DateTimeColumn get date => dateTime()();

  /// Beginn und Ende in Minuten nach Mitternacht (19:00 = 1140).
  IntColumn get startMinutes => integer().withDefault(const Constant(19 * 60))();
  IntColumn get endMinutes => integer().nullable()();
  TextColumn get location => text().nullable()();
  TextColumn get unit => text().nullable()();
  TextColumn get topic => text().nullable()();
  TextColumn get keywordId => text().nullable()();

  /// Lernziele als JSON-Liste von Texten.
  TextColumn get goals => text().withDefault(const Constant('[]'))();
  TextColumn get scenario => text().nullable()();

  /// `entwurf`, `zur_freigabe`, `freigegeben`
  TextColumn get status => text().withDefault(const Constant('entwurf'))();
  TextColumn get approvedBy => text().nullable()();
  DateTimeColumn get approvedAt => dateTime().nullable()();

  /// Anzeige der Zeiten im Alarmierungsplan: `uhrzeit` oder `relativ`.
  TextColumn get timeMode => text().withDefault(const Constant('uhrzeit'))();

  // Alarmmeldung (Ausdruck)
  TextColumn get alarmAddress => text().nullable()();
  TextColumn get alarmReporter => text().nullable()();

  /// `null` = Vorgabe aus dem Alarmstichwort übernehmen.
  BoolColumn get alarmSpecialRights => boolean().nullable()();

  /// `null` = aus dem Alarmierungsplan (Erstalarm) übernehmen.
  TextColumn get alarmVehicles => text().nullable()();

  // ab Schema-Version 3
  /// Alte, feste Kategorie (`praxis`, `theorie`, `sonderdienst`, `jugend`).
  /// Seit Version 6 nur noch für die Übernahme alter Daten und als Ersatz,
  /// wenn [categoryId] fehlt (siehe `DutyCatalog.resolve`).
  TextColumn get category => text().withDefault(const Constant('praxis'))();

  /// Vorlage statt echter Übung (Datum ist dann ohne Bedeutung).
  BoolColumn get isTemplate => boolean().withDefault(const Constant(false))();

  // Nachbesprechung
  TextColumn get debriefGood => text().withDefault(const Constant('[]'))();
  TextColumn get debriefBad => text().withDefault(const Constant('[]'))();
  TextColumn get debriefNotes => text().nullable()();
  TextColumn get debriefParticipants => text().nullable()();

  // ab Schema-Version 4: Lageskizze
  RealColumn get mapLat => real().nullable()();
  RealColumn get mapLon => real().nullable()();
  RealColumn get mapZoom => real().nullable()();

  /// Eingezeichnete Elemente als JSON (siehe `SketchItem`).
  TextColumn get sketch => text().withDefault(const Constant('[]'))();

  /// Bild der Lageskizze für die Übungsmappe (PNG, Base64).
  TextColumn get sketchPng => text().nullable()();

  // ab Schema-Version 6: frei einstellbare Kategorien
  TextColumn get categoryId => text().nullable()();
  TextColumn get dutyTypeId => text().nullable()();
}

// ---------------------------------------------------------------------------
// Kategorien und Dienstarten des Dienstplans (ab Schema-Version 6)
// ---------------------------------------------------------------------------

/// Kategorie im Dienstplan, z. B. „Übungsdienst“ oder „Jugendfeuerwehr“.
class DutyCategories extends Table with SyncColumns {
  TextColumn get name => text()();

  /// Farbe als ARGB-Wert.
  IntColumn get color => integer().withDefault(const Constant(0xFFC8102E))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Dienstart innerhalb einer Kategorie, z. B. „Praxis“ oder „Theorie“.
class DutyTypes extends Table with SyncColumns {
  TextColumn get categoryId => text()();
  TextColumn get name => text()();

  /// Kurzzeichen am Termin im Dienstplan (1–3 Zeichen).
  TextColumn get short => text().withDefault(const Constant(''))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Ablaufphase; Zeit als Minuten relativ zum Übungsbeginn.
class ExercisePhases extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  IntColumn get offsetMinutes => integer().withDefault(const Constant(0))();
  TextColumn get description => text()();
}

class ExerciseSafetyChecks extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get description => text()();
  BoolColumn get checked => boolean().withDefault(const Constant(false))();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Fahrzeug, das an der Übung teilnimmt, mit gewähltem Besetzungsmuster.
class ExerciseVehicles extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get vehicleId => text()();
  TextColumn get patternId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  // ab Schema-Version 5: Reservierung in Materialkompass
  TextColumn get reservationId => text().nullable()();

  /// `angefragt`, `bestaetigt`, `abgelehnt`, `storniert`
  TextColumn get reservationStatus => text().nullable()();
  TextColumn get reservationNote => text().nullable()();
}

/// Zwischenspeicher des Materials aus Materialkompass (nur auf diesem Gerät,
/// wird nicht über den Übungsplaner-Server abgeglichen).
class MkMaterials extends Table {
  TextColumn get id => text()();
  TextColumn get name => text()();
  TextColumn get category => text().nullable()();
  TextColumn get inventoryNo => text().nullable()();
  RealColumn get quantity => real().nullable()();
  TextColumn get unit => text().nullable()();
  TextColumn get vehicleId => text().nullable()();
  TextColumn get location => text().nullable()();
  TextColumn get status => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Person auf einer Funktion (Fahrzeugfunktion oder Führungsfunktion).
/// Eine Person darf mehrere Funktionen haben.
class ExerciseAssignments extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get functionId => text()();
  TextColumn get personId => text()();
}

/// Führungs- bzw. Sonderfunktion einer Übung (ab Schema-Version 6).
///
/// Jede Übung hat ihre eigenen Führungsfunktionen; Namen dürfen mehrfach
/// vorkommen (z. B. zwei Gruppenführer). Über [parentId] entsteht die
/// Führungsstruktur für das Organigramm. Die Person kommt aus der Besetzung
/// ([ExerciseAssignments] mit dieser ID als `functionId`), der Funkrufname
/// aus dem verknüpften Funkplan-Eintrag ([radioEntryId]).
class ExerciseLeadFunctions extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get name => text()();
  TextColumn get requiredQualificationId => text().nullable()();

  /// Übergeordnete Führungsfunktion; `null` = oberste Ebene (Einsatzleiter).
  TextColumn get parentId => text().nullable()();

  /// Geführtes Fahrzeug (Stammdaten-ID); `null` = aus der Besetzung ableiten.
  TextColumn get vehicleId => text().nullable()();

  /// Verknüpfter Eintrag im Funkplan (Funkrufname).
  TextColumn get radioEntryId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  // ab Schema-Version 7
  /// Rubrik: `fuehrung` (Organigramm) oder `durchfuehrung` (Übungsleitung,
  /// Beobachter, Mimenbetreuung …).
  TextColumn get kind => text().withDefault(const Constant('fuehrung'))();
}

/// Zeile im Alarmierungsplan. Zeiten in Minuten relativ zum Übungsbeginn.
class AlarmPlanEntries extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get label => text()();

  /// `fahrzeug`, `boot` oder `trupp`
  TextColumn get kind => text().withDefault(const Constant('fahrzeug'))();
  TextColumn get vehicleId => text().nullable()();
  IntColumn get alarmOffset => integer()();
  IntColumn get departOffset => integer().nullable()();
  IntColumn get arriveOffset => integer().nullable()();
  TextColumn get note => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();

  // ab Schema-Version 6: eigene Ziele und Slippen
  /// Ziel bzw. Einsatzort dieser Einheit (leer = Übungsort).
  TextColumn get destination => text().nullable()();

  /// Aufgabe der Einheit am Ziel.
  TextColumn get task => text().nullable()();

  /// Nur bei Booten: Eintrag des Zugfahrzeugs, das das Boot auf dem Anhänger
  /// zur Slipstelle bringt. Bis zum Slippen fährt das Boot mit diesem
  /// Fahrzeug (gleiche Alarmierung, gleiches Ausrücken). [departOffset] ist
  /// dann der Zeitpunkt, an dem das Boot im Wasser ist und ablegt.
  TextColumn get towedById => text().nullable()();

  /// Slipstelle, an der das Boot zu Wasser gelassen wird.
  TextColumn get slipLocation => text().nullable()();

  /// Ankunft des Zugfahrzeugs an der Slipstelle (Beginn des Slippens).
  IntColumn get slipOffset => integer().nullable()();
}

// ---------------------------------------------------------------------------
// Übungsunterlagen (ab Schema-Version 3)
// ---------------------------------------------------------------------------

/// Funkplan-Eintrag.
class RadioEntries extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get callSign => text()();
  TextColumn get device => text().nullable()();

  /// `bos_digital`, `bos_analog`, `dlrg_betriebsfunk`
  TextColumn get network => text().withDefault(const Constant('bos_digital'))();
  TextColumn get channel => text().nullable()();
  TextColumn get task => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Rollenkarte für eine Mime / einen Darsteller.
class RoleCards extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  IntColumn get number => integer().withDefault(const Constant(1))();
  TextColumn get name => text()();
  DateTimeColumn get birthDate => dateTime().nullable()();

  /// Alter, falls kein Geburtsdatum angegeben ist.
  IntColumn get age => integer().nullable()();
  TextColumn get preExisting => text().nullable()();
  TextColumn get illnesses => text().nullable()();
  TextColumn get symptoms => text().nullable()();
  TextColumn get injuries => text().nullable()();
  TextColumn get story => text().nullable()();

  /// Eskalationsstufen als JSON-Liste von {"stufe", "ausloeser", "verhalten"}.
  TextColumn get escalation => text().withDefault(const Constant('[]'))();
}

class MaterialItems extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get name => text()();
  TextColumn get location => text().nullable()();
  TextColumn get quantity => text().nullable()();

  /// `manuell` oder später `materialkompass`
  TextColumn get source => text().withDefault(const Constant('manuell'))();
  TextColumn get externalId => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Beobachtungspunkt einer Übung mit Bewertung.
class ObservationItems extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get description => text()();

  /// `++`, `+`, `o`, `-` oder leer
  TextColumn get rating => text().nullable()();
  TextColumn get note => text().nullable()();
  IntColumn get sortOrder => integer().withDefault(const Constant(0))();
}

/// Zentraler Katalog von Beobachtungspunkten.
class ObservationTemplates extends Table with SyncColumns {
  TextColumn get description => text()();
  TextColumn get category => text().nullable()();
}

/// Maßnahme / Erkenntnis aus der Nachbesprechung.
class Lessons extends Table with SyncColumns {
  TextColumn get exerciseId => text()();
  TextColumn get description => text()();
  TextColumn get responsible => text().nullable()();

  /// `offen`, `eingeplant`, `erledigt`
  TextColumn get status => text().withDefault(const Constant('offen'))();

  /// Übung, in die die Erkenntnis übernommen wurde.
  TextColumn get plannedInExerciseId => text().nullable()();
}

@DriftDatabase(tables: [
  Settings,
  Qualifications,
  Persons,
  PersonQualifications,
  Vehicles,
  CrewFunctions,
  CrewPatterns,
  CrewPatternFunctions,
  Keywords,
  Exercises,
  ExerciseLeadFunctions,
  ExercisePhases,
  ExerciseSafetyChecks,
  ExerciseVehicles,
  ExerciseAssignments,
  AlarmPlanEntries,
  RadioEntries,
  RoleCards,
  MaterialItems,
  ObservationItems,
  ObservationTemplates,
  Lessons,
  MkMaterials,
  DutyCategories,
  DutyTypes,
])
class AppDatabase extends _$AppDatabase {
  AppDatabase(super.e);

  /// Öffnet die Datenbankdatei am Speicherort aus [DataLocation]: im
  /// Anwendungsdatenordner des Benutzers (Windows: %APPDATA%, macOS:
  /// ~/Library/Application Support, Linux: ~/.local/share) oder im portablen
  /// Modus im Ordner neben dem Programm.
  factory AppDatabase.open(DataLocation location) => AppDatabase(driftDatabase(
        name: DataLocation.databaseName,
        native: DriftNativeOptions(databaseDirectory: () async => location.directory),
      ));

  @override
  // 6: Kategorien des Dienstplans; 7/8: Führungsfunktionen je Übung;
  // 9: Slippen im Alarmierungsplan, mehrere Funkrufnamen je Fahrzeug.
  // Vorabversionen haben 6 und 7 unterschiedlich belegt, deshalb prüfen die
  // Schritte ab 6, was tatsächlich vorhanden ist.
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            final List<TableInfo<Table, Object?>> added = [exercises, exercisePhases, exerciseSafetyChecks, exerciseVehicles, exerciseAssignments, alarmPlanEntries];
            for (final t in added) {
              await m.createTable(t);
            }
          }
          if (from < 3) {
            // Bei Version 1 wurde die Übungstabelle eben schon vollständig angelegt.
            for (final c in from < 2 ? const <GeneratedColumn<Object>>[] : <GeneratedColumn<Object>>[
              exercises.category,
              exercises.isTemplate,
              exercises.debriefGood,
              exercises.debriefBad,
              exercises.debriefNotes,
              exercises.debriefParticipants,
            ]) {
              await m.addColumn(exercises, c);
            }
            final List<TableInfo<Table, Object?>> added = [radioEntries, roleCards, materialItems, observationItems, observationTemplates, lessons];
            for (final t in added) {
              await m.createTable(t);
            }
          }
          if (from < 5) {
            await m.createTable(mkMaterials);
          }
          if (from >= 2 && from < 5) {
            for (final c in <GeneratedColumn<Object>>[exerciseVehicles.reservationId, exerciseVehicles.reservationStatus, exerciseVehicles.reservationNote]) {
              await m.addColumn(exerciseVehicles, c);
            }
          }
          if (from >= 2 && from < 9) {
            // Version 9: neue Spalten (nur ergänzen, was noch fehlt; fehlende
            // Tabellen legt danach repairSchema() vollständig an).
            final added = <(TableInfo<Table, Object?>, GeneratedColumn<Object>)>[
              (alarmPlanEntries, alarmPlanEntries.destination),
              (alarmPlanEntries, alarmPlanEntries.task),
              (alarmPlanEntries, alarmPlanEntries.towedById),
              (alarmPlanEntries, alarmPlanEntries.slipLocation),
              (alarmPlanEntries, alarmPlanEntries.slipOffset),
            ];
            for (final (t, c) in added) {
              if (await _hasTable(t.actualTableName) && !await _hasColumn(t.actualTableName, c.name)) await m.addColumn(t, c);
            }
            // Mehrere Funkrufnamen je Fahrzeug: bisherigen Funkrufnamen als
            // BOS-Digitalfunk-Rufnamen übernehmen.
            if (await _hasTable('vehicles') && !await _hasColumn('vehicles', 'call_signs')) {
              await m.addColumn(vehicles, vehicles.callSigns);
              await migrateCallSigns();
            }
          }
          if (from >= 2 && from < 4) {
            for (final c in <GeneratedColumn<Object>>[exercises.mapLat, exercises.mapLon, exercises.mapZoom, exercises.sketch, exercises.sketchPng]) {
              await m.addColumn(exercises, c);
            }
          }
          if (from < 8) {
            // Kategorien und Dienstarten des Dienstplans.
            if (!await _hasTable('duty_categories')) {
              await m.createTable(dutyCategories);
              await m.createTable(dutyTypes);
              for (final c in [exercises.categoryId, exercises.dutyTypeId]) {
                if (await _hasTable('exercises') && !await _hasColumn('exercises', c.name)) await m.addColumn(exercises, c);
              }
              await migrateLegacyCategories(this);
            }
            // Zuletzt, weil hier schon mit dem vollständigen Schema gelesen wird.
            if (!await _hasTable('exercise_lead_functions')) {
              await m.createTable(exerciseLeadFunctions);
              if (from >= 2) await migrateLeadFunctions(this);
            } else if (!await _hasColumn('exercise_lead_functions', 'kind')) {
              await m.addColumn(exerciseLeadFunctions, exerciseLeadFunctions.kind);
              await migrateRunFunctions(this);
            }
          }
        },
        beforeOpen: (details) async {
          if (!details.wasCreated) await repairSchema();
        },
      );

  /// Übernimmt den bisherigen Funkrufnamen in die Liste der Funkrufnamen.
  Future<void> migrateCallSigns() => customStatement(
        "UPDATE vehicles SET call_signs = json_array(json_object('netz', 'bos_digital', 'rufname', call_sign)) "
        "WHERE call_sign IS NOT NULL AND call_sign <> '' AND call_signs = '[]'",
      );

  Future<bool> _hasTable(String name) async =>
      (await customSelect("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?", variables: [Variable.withString(name)]).get()).isNotEmpty;

  Future<bool> _hasColumn(String table, String column) async =>
      (await customSelect('PRAGMA table_info("$table")').get()).any((r) => r.read<String>('name') == column);

  /// Ergänzt fehlende Tabellen und Spalten (z. B. nach einem abgebrochenen
  /// Update oder wenn zwischendurch ein Zwischenstand der App lief).
  /// Vorhandene Daten bleiben unverändert. Gibt die reparierten Namen zurück.
  Future<List<String>> repairSchema() async {
    final repaired = <String>[];
    final m = createMigrator();
    final existing = {
      for (final r in await customSelect("SELECT name FROM sqlite_master WHERE type = 'table'").get()) r.read<String>('name'),
    };
    for (final t in allTables) {
      if (!existing.contains(t.actualTableName)) {
        await m.createTable(t);
        repaired.add(t.actualTableName);
        continue;
      }
      final cols = {for (final r in await customSelect('PRAGMA table_info("${t.actualTableName}")').get()) r.read<String>('name')};
      for (final c in t.$columns) {
        if (!cols.contains(c.name)) {
          await m.addColumn(t, c);
          repaired.add('${t.actualTableName}.${c.name}');
        }
      }
    }
    if (repaired.contains('vehicles.call_signs')) await migrateCallSigns();
    if (repaired.contains(dutyCategories.actualTableName) || repaired.contains('exercises.category_id')) {
      await migrateLegacyCategories(this);
    }
    // Führungsfunktionen: Vorgaben und bisherige Besetzung übernehmen.
    if (repaired.contains(exerciseLeadFunctions.actualTableName)) {
      await migrateLeadFunctions(this);
    } else if (repaired.contains('${exerciseLeadFunctions.actualTableName}.kind')) {
      await migrateRunFunctions(this);
    }
    return repaired;
  }

  static DateTime now() => DateTime.now().toUtc();
}
