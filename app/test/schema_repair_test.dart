import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uebungsplaner/data/database.dart';
import 'package:uebungsplaner/data/exercise_repository.dart';
import 'package:uebungsplaner/data/repositories.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  test('Reparatur legt fehlende Teile an und bewahrt Daten', () async {
    final db = AppDatabase(NativeDatabase.memory());
    final repo = Repositories(db);
    await repo.settings.set('profile_id', 'dlrg');
    final id = await repo.exercises.create(ExerciseInput(title: 'Badesee', date: DateTime(2027, 6, 1), startMinutes: 1080));
    await db.customStatement('DROP TABLE duty_categories');
    await db.customStatement('DROP TABLE duty_types');
    await db.customStatement('ALTER TABLE exercises DROP COLUMN duty_type_id');

    final repaired = await db.repairSchema();
    expect(repaired, containsAll(['duty_categories', 'duty_types', 'exercises.duty_type_id']));
    expect(await db.select(db.dutyCategories).get(), isNotEmpty);
    expect((await repo.exercises.detail(id))!.exercise.title, 'Badesee');
    expect(await db.repairSchema(), isEmpty, reason: 'zweiter Lauf findet nichts mehr');
    await db.close();
  });
}
