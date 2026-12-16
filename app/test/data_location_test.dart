import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart' as sql;
import 'package:uebungsplaner/data/data_location.dart';
import 'package:uebungsplaner/data/database.dart';
import 'package:uebungsplaner/data/repositories.dart';

void main() {
  late Directory tmp;
  late Directory program;
  late Directory standard;
  final sep = Platform.pathSeparator;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('datenort');
    program = Directory('${tmp.path}${sep}stick')..createSync();
    standard = Directory('${tmp.path}${sep}appdata')..createSync();
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<DataLocation> resolve({bool supported = true}) =>
      DataLocation.resolve(programDirectory: supported ? program : null, standard: () async => standard);

  test('ohne Ordner neben dem Programm: Anwendungsdatenordner', () async {
    final loc = await resolve();
    expect(loc.portable, isFalse);
    expect(loc.directory.path, standard.path);
    expect(loc.problem, isNull);
  });

  test('mit Ordner Uebungsplaner-Daten neben dem Programm: portabel', () async {
    Directory('${program.path}$sep${DataLocation.folderName}').createSync();
    final loc = await resolve();
    expect(loc.portable, isTrue);
    expect(loc.directory.path, '${program.path}$sep${DataLocation.folderName}');
    expect(loc.databaseFile.path, endsWith('${DataLocation.folderName}${sep}uebungsplaner.sqlite'));
  });

  test('auf Systemen ohne portablen Modus zählt der Ordner nicht', () async {
    Directory('${program.path}$sep${DataLocation.folderName}').createSync();
    final loc = await resolve(supported: false);
    expect(loc.portable, isFalse);
  });

  test('Pfade im Datenordner werden portabel relativ gespeichert', () async {
    Directory('${program.path}$sep${DataLocation.folderName}').createSync();
    final loc = await resolve();
    final map = '${loc.directory.absolute.path}${sep}karten${sep}offline.mbtiles';
    expect(loc.toStored(map), 'karten/offline.mbtiles');
    expect(loc.fromStored('karten/offline.mbtiles'), map);
    // Dateien außerhalb und alte absolute Pfade bleiben, wie sie sind.
    final outside = '${standard.absolute.path}${sep}x.mbtiles';
    expect(loc.toStored(outside), outside);
    expect(loc.fromStored(outside), outside);
    expect(loc.fromStored(r'C:\Karten\x.mbtiles'), r'C:\Karten\x.mbtiles');
  });

  test('nicht portabel bleiben Pfade absolut', () async {
    final loc = await resolve();
    final map = '${standard.absolute.path}${sep}karten${sep}offline.mbtiles';
    expect(loc.toStored(map), map);
  });

  test('Einrichten kopiert Datenbank und Offline-Karte neben das Programm', () async {
    final loc = await resolve();
    final repo = Repositories(AppDatabase(NativeDatabase.memory()));
    await repo.settings.set(SettingsRepository.orgName, 'FF Musterstadt');
    final map = File('${standard.path}${sep}karte.mbtiles')..writeAsStringSync('kacheln');
    await repo.settings.set('map_mbtiles', map.path);

    final dir = await loc.setUpPortable((target) => repo.db.customStatement('VACUUM INTO ?', [target]), programDir: program);
    await repo.db.close();

    expect(dir.path, '${program.path}$sep${DataLocation.folderName}');
    final portable = await resolve();
    expect(portable.portable, isTrue);
    expect(File('${dir.path}${sep}karten${sep}offline.mbtiles').readAsStringSync(), 'kacheln');

    final copy = Repositories(AppDatabase(NativeDatabase(portable.databaseFile)));
    expect(await copy.settings.get(SettingsRepository.orgName), 'FF Musterstadt');
    expect(await copy.settings.get('map_mbtiles'), 'karten/offline.mbtiles');
    await copy.db.close();
  });

  test('schlägt das Kopieren fehl, bleibt kein halber Ordner zurück', () async {
    final loc = await resolve();
    await expectLater(loc.setUpPortable((_) async => throw const FileSystemException('voll'), programDir: program), throwsA(isA<FileSystemException>()));
    expect(Directory('${program.path}$sep${DataLocation.folderName}').existsSync(), isFalse);
  });

  test('Offline-Karte, die es nicht mehr gibt, wird nicht mitgenommen', () async {
    final loc = await resolve();
    final repo = Repositories(AppDatabase(NativeDatabase.memory()));
    await repo.settings.set('map_mbtiles', '${standard.path}${sep}weg.mbtiles');
    final dir = await loc.setUpPortable((target) => repo.db.customStatement('VACUUM INTO ?', [target]), programDir: program);
    await repo.db.close();
    final db = sql.sqlite3.open('${dir.path}${sep}uebungsplaner.sqlite');
    expect(db.select("SELECT * FROM settings WHERE key = 'map_mbtiles'"), isEmpty);
    db.close();
  });

  test('schreibgeschützter Ordner: Hinweis und Anwendungsdatenordner', () async {
    if (Platform.isWindows) return; // Schreibschutz per chmod nur unter Linux/macOS
    final dir = Directory('${program.path}$sep${DataLocation.folderName}')..createSync();
    Process.runSync('chmod', ['555', dir.path]);
    addTearDown(() => Process.runSync('chmod', ['755', dir.path]));
    if (DataLocation.isWritable(dir)) return; // als root greift der Schreibschutz nicht
    final loc = await resolve();
    expect(loc.portable, isFalse);
    expect(loc.directory.path, standard.path);
    expect(loc.problem, contains('schreibgeschützt'));
  });
}
