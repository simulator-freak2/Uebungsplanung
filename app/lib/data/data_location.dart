import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart' as sql;

/// Wo die App ihre Daten (Datenbank, Offline-Karten) ablegt.
///
/// Normalfall: im Anwendungsdatenordner des Benutzers auf diesem Computer.
///
/// **Portabler Modus** (Windows und Linux): Liegt neben dem Programm ein Ordner
/// [folderName], speichert die App alles dort, z. B. auf einem USB-Stick.
/// Pfade zu Dateien in diesem Ordner werden relativ gespeichert, damit ein
/// anderer Laufwerksbuchstabe nichts ausmacht.
///
/// Unter macOS geht das nicht: Die App läuft in der Sandbox und darf neben
/// sich nichts schreiben.
class DataLocation {
  const DataLocation._(this.directory, {this.portable = false, this.problem});

  /// Name des Ordners neben dem Programm, der den portablen Modus einschaltet.
  static const folderName = 'Uebungsplaner-Daten';

  /// Dateiname der Datenbank (ohne Endung, so wie drift ihn erwartet).
  static const databaseName = 'uebungsplaner';

  /// Ordner, in dem Datenbank und Karten liegen.
  final Directory directory;

  /// true, wenn die Daten neben dem Programm liegen.
  final bool portable;

  /// Hinweis, wenn der portable Ordner da ist, aber nicht benutzt werden kann.
  final String? problem;

  static DataLocation? _current;

  /// Der beim Start ermittelte Speicherort.
  static DataLocation get current => _current ?? (throw StateError('DataLocation.init() wurde nicht aufgerufen'));

  /// false in Tests, die die App ohne [init] aufbauen.
  static bool get isInitialized => _current != null;

  /// Macht aus einem gespeicherten Pfad (siehe [toStored]) einen vollständigen.
  /// Ohne ermittelten Speicherort (z. B. in Tests) bleibt der Pfad, wie er ist.
  static String resolveStored(String stored) => _current?.fromStored(stored) ?? stored;

  /// Gibt es den portablen Modus auf diesem System?
  static bool get supported => Platform.isWindows || Platform.isLinux;

  /// Ordner, in dem die Programmdatei liegt.
  static Directory get programDirectory => File(Platform.resolvedExecutable).parent;

  /// Ermittelt den Speicherort einmal beim Programmstart.
  static Future<DataLocation> init() async => _current = await resolve(
        programDirectory: supported ? programDirectory : null,
        standard: getApplicationSupportDirectory,
      );

  /// Entscheidet, wo die Daten liegen. [programDirectory] ist null, wenn es
  /// den portablen Modus auf diesem System nicht gibt.
  static Future<DataLocation> resolve({Directory? programDirectory, required Future<Directory> Function() standard}) async {
    if (programDirectory != null) {
      final dir = portableDirectoryOf(programDirectory);
      if (dir.existsSync()) {
        if (isWritable(dir)) return DataLocation._(dir, portable: true);
        return DataLocation._(await standard(),
            problem: 'Neben dem Programm gibt es den Ordner „$folderName“, er ist aber schreibgeschützt. '
                'Die Daten werden deshalb auf diesem Computer gespeichert.');
      }
    }
    return DataLocation._(await standard());
  }

  static Directory portableDirectoryOf(Directory programDirectory) => Directory(_join(programDirectory.path, folderName));

  /// Prüft, ob in [dir] geschrieben werden darf (legt dazu kurz eine Datei an).
  static bool isWritable(Directory dir) {
    final probe = File(_join(dir.path, '.schreibtest-$pid'));
    try {
      probe.writeAsStringSync('');
      probe.deleteSync();
      return true;
    } on FileSystemException {
      return false;
    }
  }

  File get databaseFile => File(_join(directory.path, '$databaseName.sqlite'));

  /// Ordner für Offline-Karten.
  Directory get mapsDirectory => Directory(_join(directory.path, 'karten'));

  /// Pfad zum Speichern in den Einstellungen: im portablen Modus relativ zum
  /// Datenordner, wenn die Datei darin liegt.
  String toStored(String path) {
    if (!portable) return path;
    final base = directory.absolute.path + Platform.pathSeparator;
    if (!path.startsWith(base)) return path;
    return path.substring(base.length).replaceAll(r'\', '/');
  }

  /// Umkehrung von [toStored]: macht aus einem relativen Pfad wieder einen
  /// vollständigen.
  String fromStored(String stored) {
    if (_isAbsolute(stored)) return stored;
    return _join(directory.absolute.path, stored.replaceAll('/', Platform.pathSeparator));
  }

  /// Kann der portable Modus von hier aus eingerichtet werden?
  bool get canSetUpPortable =>
      supported && !portable && problem == null && !portableDirectoryOf(programDirectory).existsSync() && isWritable(programDirectory);

  /// Richtet den portablen Modus neben dem Programm ein: legt den Ordner an,
  /// schreibt mit [copyDatabase] eine Kopie der Datenbank hinein und nimmt die
  /// Offline-Karte mit. Gilt ab dem nächsten Programmstart.
  Future<Directory> setUpPortable(Future<void> Function(String target) copyDatabase, {Directory? programDir}) async {
    final target = DataLocation._(portableDirectoryOf(programDir ?? programDirectory), portable: true);
    target.directory.createSync(recursive: true);
    try {
      final dbPath = target.databaseFile.path;
      await copyDatabase(dbPath);
      final db = sql.sqlite3.open(dbPath);
      try {
        // Offline-Karte mitnehmen und relativ eintragen.
        final rows = db.select('SELECT value FROM settings WHERE key = ?', ['map_mbtiles']);
        if (rows.isNotEmpty) {
          final source = File(fromStored(rows.first['value'] as String));
          if (source.existsSync()) {
            target.mapsDirectory.createSync(recursive: true);
            final copy = await source.copy(_join(target.mapsDirectory.path, 'offline.mbtiles'));
            db.execute('UPDATE settings SET value = ? WHERE key = ?', [target.toStored(copy.absolute.path), 'map_mbtiles']);
          } else {
            db.execute('DELETE FROM settings WHERE key = ?', ['map_mbtiles']);
          }
        }
      } finally {
        db.close();
      }
    } catch (_) {
      // Halb eingerichteten Ordner nicht stehen lassen, sonst startet die App
      // beim nächsten Mal mit leerer Datenbank.
      if (target.directory.existsSync()) target.directory.deleteSync(recursive: true);
      rethrow;
    }
    return target.directory;
  }

  static String _join(String a, String b) => a.endsWith(Platform.pathSeparator) ? '$a$b' : '$a${Platform.pathSeparator}$b';

  static bool _isAbsolute(String p) => p.startsWith('/') || p.startsWith(r'\') || RegExp(r'^[A-Za-z]:[\\/]').hasMatch(p);
}
