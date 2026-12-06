import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/data/db/database.dart' hide ExerciseMuscle;
import 'package:missionfit/data/workout/workout_queries.dart';
import 'package:missionfit/domain/body_map.dart';
import 'package:missionfit/domain/muscle_coverage.dart';
import 'package:missionfit/domain/records.dart';
import 'package:missionfit/domain/week.dart';

const uid = 'u1';
const ts = '2026-01-01T00:00:00Z';

void main() {
  late AppDatabase db;
  late WorkoutQueries q;
  // Pazartesi 2026-11-16 haftası.
  final window = weekWindowForDate('2026-11-18', WeekStartsOn.monday);

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    q = WorkoutQueries(db);
    for (final (i, m) in bodyMapMuscles.indexed) {
      final region = switch (m) {
        'chest' => 'chest',
        'shoulders' => 'shoulders',
        'biceps' || 'triceps' || 'forearms' => 'arms',
        'abs' || 'obliques' => 'core',
        'traps' || 'lats' || 'lower_back' => 'back',
        _ => 'legs',
      };
      await db
          .into(db.muscleGroups)
          .insert(
            MuscleGroupsCompanion.insert(
              id: 'm-$m',
              slug: m,
              nameTr: m,
              bodyRegion: region,
              view: 'front',
              createdAt: ts,
              sortOrder: Value(i),
            ),
          );
    }
    Future<void> ex(
      String id,
      String name,
      String tracking,
      String equip,
      List<(String, String)> muscles,
    ) async {
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: id,
              slug: id,
              nameTr: name,
              nameEn: id,
              equipment: equip,
              type: 'strength',
              tracking: tracking,
              metValue: 5,
              createdAt: ts,
            ),
          );
      for (final (m, role) in muscles) {
        await db
            .into(db.exerciseMuscles)
            .insert(
              ExerciseMusclesCompanion.insert(exerciseId: id, muscleGroupId: 'm-$m', role: role),
            );
      }
    }

    await ex('bench', 'Bench Press', 'weight_reps', 'barbell', [
      ('chest', 'primary'),
      ('triceps', 'secondary'),
      ('shoulders', 'secondary'),
    ]);
    await ex('dips', 'Dips', 'reps', 'bodyweight', [
      ('triceps', 'primary'),
      ('chest', 'secondary'),
    ]);
    await ex('pecdeck', 'Pec Deck', 'weight_reps', 'machine', [('chest', 'primary')]);
    await ex('fly', 'Fly', 'weight_reps', 'cable', [('chest', 'primary')]);
    await ex('pushup', 'Şınav', 'reps', 'bodyweight', [('chest', 'primary')]);
    await ex('squat', 'Squat', 'weight_reps', 'barbell', [('quads', 'primary')]);
  });
  tearDown(() => db.close());

  Future<void> session(
    String id,
    String date,
    String status, {
    String start = '10:00',
    String name = 'Antrenman',
    String weekKey = '2026-11-16',
  }) async {
    await db
        .into(db.workoutSessions)
        .insert(
          WorkoutSessionsCompanion.insert(
            id: id,
            userId: uid,
            name: Value(name),
            startedAt: '${date}T$start:00Z',
            endedAt: Value(status == 'active' ? null : '${date}T11:00:00Z'),
            localDate: date,
            weekKey: weekKey,
            status: Value(status),
            createdAt: ts,
            updatedAt: ts,
          ),
        );
  }

  Future<void> set(
    String sid,
    String ex,
    int order,
    int idx, {
    int reps = 8,
    double? kg = 50,
    String at = '10:05',
  }) async {
    final date = (await (db.select(
      db.workoutSessions,
    )..where((t) => t.id.equals(sid))).getSingle()).localDate;
    await db
        .into(db.sessionSets)
        .insert(
          SessionSetsCompanion.insert(
            id: '$sid-$ex-$idx',
            sessionId: sid,
            userId: uid,
            exerciseId: ex,
            exerciseOrder: order,
            setIndex: idx,
            reps: Value(reps),
            weightKg: Value(kg),
            completedAt: '${date}T$at:00Z',
            updatedAt: ts,
          ),
        );
  }

  group('watchWeek', () {
    test('bench 4 set: göğüs 4, triceps 2, seviye 2, son gün', () async {
      await session('s1', '2026-11-16', 'completed');
      for (var i = 1; i <= 4; i++) {
        await set('s1', 'bench', 0, i);
      }
      final m = await q.watchWeek(uid, window).first;
      expect(m.muscleSets['chest'], 4);
      expect(m.muscleSets['triceps'], 2);
      expect(m.muscleSets['shoulders'], 2);
      expect(m.levels['chest'], 2);
      expect(m.levels['triceps'], 1);
      expect(m.levels['quads'], 0);
      expect(m.lastWorked['chest'], '2026-11-16');
      expect(m.lastWorked['quads'], isNull);
      expect(m.totalSets, 4);
      expect(m.musclesWorked, 3); // göğüs, triceps, omuz
    });

    test('önceki hafta ve abandoned sayılmaz, active sayılır', () async {
      await session('old', '2026-11-10', 'completed');
      await set('old', 'bench', 0, 1);
      await session('ab', '2026-11-17', 'abandoned');
      await set('ab', 'bench', 0, 1);
      await session('act', '2026-11-18', 'active');
      await set('act', 'squat', 0, 1);
      final m = await q.watchWeek(uid, window).first;
      expect(m.muscleSets['chest'], 0);
      expect(m.muscleSets['quads'], 1);
      expect(m.totalSets, 1);
    });

    test('yeni set gelince akış yeniden yayar', () async {
      await session('s1', '2026-11-16', 'completed');
      final it = q.watchWeek(uid, window).map((m) => m.totalSets);
      final expectation = expectLater(it, emitsInOrder([0, 1]));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await set('s1', 'bench', 0, 1);
      await expectation;
    });
  });

  group('lastSessionSets', () {
    test('en son tamamlanan oturum, setIndex sırasıyla, UTC', () async {
      await session('a', '2026-11-10', 'completed');
      await set('a', 'bench', 0, 1, reps: 5);
      await session('b', '2026-11-12', 'completed');
      await set('b', 'bench', 0, 2, reps: 7);
      await set('b', 'bench', 0, 1, reps: 6);
      await session('c', '2026-11-18', 'active');
      await set('c', 'bench', 0, 1, reps: 9);
      final sets = await q.lastSessionSets(uid, 'bench');
      expect(sets.map((s) => s.setIndex), [1, 2]);
      expect(sets.map((s) => s.reps), [6, 7]);
      expect(sets.first.completedAt.isUtc, isTrue);
      expect(sets.first.completedAt, DateTime.utc(2026, 11, 12, 10, 5));
      final ex = await q.lastSessionSets(uid, 'bench', excludingSessionId: 'b');
      expect(ex.map((s) => s.reps), [5]);
      expect(await q.lastSessionSets(uid, 'squat'), isEmpty);
    });
  });

  group('recent', () {
    test('tamamlananlar yeniden eskiye, hareket ve set sayısı', () async {
      await session('a', '2026-11-10', 'completed', name: 'A');
      await set('a', 'bench', 0, 1);
      await session('b', '2026-11-12', 'completed', name: 'B');
      await set('b', 'squat', 0, 1);
      await set('b', 'bench', 1, 1);
      await set('b', 'bench', 1, 2);
      await session('c', '2026-11-18', 'active', name: 'C');
      final r = await q.recent(uid, limit: 3);
      expect(r.map((e) => e.sessionId), ['b', 'a']);
      expect(r.first.exerciseIds, ['squat', 'bench']);
      expect(r.first.setCount, 3);
      expect(r.first.name, 'B');
      expect(r.first.startedAt, DateTime.utc(2026, 11, 12, 10));
      expect((await q.recent(uid, limit: 1)).length, 1);
    });
  });

  group('exercisesForRegion', () {
    test('yapılanlar önce (son yapılan başta), sonra katalog ada göre', () async {
      await session('a', '2026-11-10', 'completed');
      await set('a', 'bench', 0, 1);
      await session('b', '2026-11-12', 'completed');
      await set('b', 'dips', 0, 1);
      final r = await q.exercisesForRegion(uid, BodyRegion.chest);
      expect(r.map((e) => e.id), ['dips', 'bench', 'fly', 'pecdeck', 'pushup']);
      expect(r.first.lastDoneAt, DateTime.utc(2026, 11, 12, 10, 5));
      expect(r.last.lastDoneAt, isNull);
      expect(r.first.tracking, 'reps');
      expect(r.first.equipment, 'bodyweight');
    });
  });

  group('exercisesForRegion yardımcı kas', () {
    test('yapmamış kullanıcıda birincil önce, sonra yardımcı', () async {
      final r = await q.exercisesForRegion(uid, BodyRegion.chest);
      expect(r.map((e) => e.id), ['bench', 'fly', 'pecdeck', 'pushup', 'dips']);
    });
  });

  group('searchExercises', () {
    test('Türkçe büyük/küçük harf duyarsız', () async {
      final a = await q.searchExercises('şınav');
      final b = await q.searchExercises('ŞINAV');
      expect(a.map((e) => e.id), ['pushup']);
      expect(b.map((e) => e.id), ['pushup']);
      expect((await q.searchExercises('  ')).length, 6);
    });
  });

  group('recentExercises', () {
    test('recentExercises orders by last done and limits', () async {
      await session('s1', '2026-11-10', 'completed');
      await set('s1', 'bench', 0, 1, at: '10:05');
      await set('s1', 'squat', 1, 1, at: '10:15');
      await session('s2', '2026-11-12', 'completed');
      await set('s2', 'dips', 0, 1, at: '09:00');
      await set('s2', 'bench', 1, 1, at: '09:30');

      final r = await q.recentExercises(uid, limit: 2);
      expect(r.map((e) => e.id), ['bench', 'dips']);
      expect(r[0].nameTr, 'Bench Press');
      expect(r[0].lastDoneAt, DateTime.utc(2026, 11, 12, 9, 30));
      expect(r[0].region, BodyRegion.chest);
      expect(r[1].lastDoneAt, DateTime.utc(2026, 11, 12, 9, 0));
      expect(r[1].region, BodyRegion.arms);

      expect((await q.recentExercises(uid)).map((e) => e.id), ['bench', 'dips', 'squat']);
      expect(await q.recentExercises('u2'), isEmpty);
    });
  });

  group('exercisesByIds', () {
    test('ad, takip, ekipman ve birincil kasın bölgesi', () async {
      final m = await q.exercisesByIds(['bench', 'dips', 'yok']);
      expect(m.keys, unorderedEquals(['bench', 'dips']));
      expect(m['bench']!.nameTr, 'Bench Press');
      expect(m['bench']!.region, BodyRegion.chest);
      expect(m['dips']!.region, BodyRegion.arms);
      expect(m['dips']!.tracking, 'reps');
      expect(await q.exercisesByIds(const []), isEmpty);
    });
  });

  group('templatePlan', () {
    test('targetSets ve restSeconds şablondan', () async {
      await db
          .into(db.workoutTemplates)
          .insert(
            WorkoutTemplatesCompanion.insert(
              id: 't',
              slug: 't',
              nameTr: 'T',
              level: 'beginner',
              createdAt: ts,
            ),
          );
      await db
          .into(db.workoutTemplateExercises)
          .insert(
            WorkoutTemplateExercisesCompanion.insert(
              id: 'te2',
              templateId: 't',
              exerciseId: 'squat',
              orderIndex: 1,
              sets: 5,
              restSeconds: const Value(120),
            ),
          );
      await db
          .into(db.workoutTemplateExercises)
          .insert(
            WorkoutTemplateExercisesCompanion.insert(
              id: 'te1',
              templateId: 't',
              exerciseId: 'bench',
              orderIndex: 0,
              sets: 4,
              restSeconds: const Value(60),
            ),
          );
      final p = await q.templatePlan('t');
      expect(p, hasLength(2));
      expect(p[0].exerciseId, 'bench');
      expect(p[0].targetSets, 4);
      expect(p[0].restSeconds, 60);
      expect(p[0].tracking, 'weight_reps');
      expect(p[0].equipment, 'barbell');
      expect(p[1].targetSets, 5);
      expect(p[1].restSeconds, 120);
    });
  });

  group('muscleGroups', () {
    test('sıra sırasıyla slug, Türkçe ad ve üst bölge', () async {
      final g = await q.watchMuscleGroups().first;
      expect(g.map((e) => e.slug), bodyMapMuscles);
      expect(g.first.nameTr, 'chest');
      expect(g.first.region, BodyRegion.chest);
      expect(g.firstWhere((e) => e.slug == 'lats').region, BodyRegion.back);
    });
  });

  group('templates', () {
    test('sortOrder sırasıyla, hareket sayısıyla', () async {
      for (final (id, order) in [('b', 2), ('a', 1)]) {
        await db
            .into(db.workoutTemplates)
            .insert(
              WorkoutTemplatesCompanion.insert(
                id: id,
                slug: id,
                nameTr: 'Program $id',
                description: Value('Açıklama $id'),
                level: 'beginner',
                sortOrder: Value(order),
                createdAt: ts,
              ),
            );
      }
      for (final (i, ex) in ['bench', 'squat'].indexed) {
        await db
            .into(db.workoutTemplateExercises)
            .insert(
              WorkoutTemplateExercisesCompanion.insert(
                id: 'te$i',
                templateId: 'a',
                exerciseId: ex,
                orderIndex: i,
                sets: 3,
              ),
            );
      }
      final t = await q.watchTemplates().first;
      expect(t.map((e) => e.id), ['a', 'b']);
      expect(t[0].nameTr, 'Program a');
      expect(t[0].description, 'Açıklama a');
      expect(t[0].level, 'beginner');
      expect(t[0].exerciseCount, 2);
      expect(t[1].exerciseCount, 0);
    });

    test('şablon satırları sonradan gelince akış yeniden yayar', () async {
      final seen = <int>[];
      final sub = q.watchTemplates().listen((l) => seen.add(l.length));
      await pumpEventQueue();
      await db
          .into(db.workoutTemplates)
          .insert(
            WorkoutTemplatesCompanion.insert(
              id: 'x',
              slug: 'x',
              nameTr: 'X',
              level: 'beginner',
              createdAt: ts,
            ),
          );
      await pumpEventQueue();
      await sub.cancel();
      expect(seen, [0, 1]);
    });
  });

  group('oturum özeti', () {
    test('sessionBodyMap yalnızca o oturumu sayar; birincil 1, ikincil 0,5', () async {
      await session('s1', '2026-11-16', 'completed');
      for (var i = 1; i <= 4; i++) {
        await set('s1', 'bench', 0, i);
      }
      await set('s1', 'dips', 1, 1);
      // Aynı haftadaki başka oturum sayılmaz.
      await session('s2', '2026-11-17', 'completed');
      for (var i = 1; i <= 10; i++) {
        await set('s2', 'squat', 0, i);
      }
      final m = await q.sessionBodyMap('s1');
      expect(m.muscleSets['chest'], 4.5);
      expect(m.muscleSets['triceps'], 3);
      expect(m.muscleSets['shoulders'], 2);
      expect(m.muscleSets['quads'], 0);
      expect(m.levels['chest'], 2);
      expect(m.levels['triceps'], 1);
      expect(m.levels['quads'], 0);
      expect(m.totalSets, 5);
      expect(m.musclesWorked, 3);
    });

    test('sessionBodyMap: bilinmeyen oturum boş', () async {
      final m = await q.sessionBodyMap('yok');
      expect(m.totalSets, 0);
      expect(m.levels.values.every((l) => l == 0), isTrue);
    });

    test('sessionSummary: zamanlar, kalori ve MET ile setler', () async {
      await session('s1', '2026-11-16', 'completed', name: 'Göğüs');
      await db
          .update(db.workoutSessions)
          .write(const WorkoutSessionsCompanion(estimatedKcal: Value(210)));
      await set('s1', 'bench', 0, 1, reps: 8, kg: 60);
      await set('s1', 'dips', 1, 1, reps: 10, kg: null);
      final s = (await q.sessionSummary('s1'))!;
      expect(s.name, 'Göğüs');
      expect(s.startedAt, DateTime.utc(2026, 11, 16, 10));
      expect(s.endedAt, DateTime.utc(2026, 11, 16, 11));
      expect(s.estimatedKcal, 210);
      expect(s.sets.map((x) => x.exerciseId), ['bench', 'dips']);
      expect(s.sets.first.met, 5);
      expect(s.sets.first.weightKg, 60);
      expect(s.sets.last.weightKg, isNull);
      expect(await q.sessionSummary('yok'), isNull);
    });
  });

  group('2b geçmiş', () {
    test('exerciseHistory: son iki tamamlanmış oturum; active/abandoned ve setsiz hariç', () async {
      await session('s1', '2026-11-01', 'completed');
      await set('s1', 'bench', 0, 1, reps: 5);
      await session('s2', '2026-11-08', 'completed');
      await set('s2', 'bench', 0, 2, reps: 7);
      await set('s2', 'bench', 0, 1, reps: 6);
      await session('s3', '2026-11-15', 'completed');
      await set('s3', 'bench', 0, 1, reps: 8);
      await set('s3', 'bench', 0, 2, reps: 9);
      // Seti olmayan tamamlanmış oturum ve süren/terk edilen oturumlar sayılmaz.
      await session('s_empty', '2026-11-16', 'completed');
      await set('s_empty', 'squat', 0, 1, reps: 5);
      await session('s_act', '2026-11-17', 'active');
      await set('s_act', 'bench', 0, 1, reps: 12);
      await session('s_ab', '2026-11-18', 'abandoned');
      await set('s_ab', 'bench', 0, 1, reps: 15);

      final h = await q.exerciseHistory(uid, 'bench');
      expect(h.last.map((s) => (s.setIndex, s.reps)), [(1, 8), (2, 9)]);
      expect(h.previous.map((s) => (s.setIndex, s.reps)), [(1, 6), (2, 7)]);
      expect(h.lastAt, DateTime.utc(2026, 11, 15, 10));
      expect(h.lastAt!.isUtc, isTrue);

      final ex = await q.exerciseHistory(uid, 'bench', excludingSessionId: 's3');
      expect(ex.last.map((s) => s.reps), [6, 7]);
      expect(ex.previous.map((s) => s.reps), [5]);
      expect(ex.lastAt, DateTime.utc(2026, 11, 8, 10));
    });

    test('exerciseHistory: geçmiş yoksa boş ve lastAt null', () async {
      final h = await q.exerciseHistory(uid, 'squat');
      expect(h.last, isEmpty);
      expect(h.previous, isEmpty);
      expect(h.lastAt, isNull);
    });

    test('exerciseSets: iki oturumun setleri birlikte döner, excludingSessionId hariç', () async {
      await session('s1', '2026-11-10', 'completed');
      await set('s1', 'bench', 0, 1, reps: 5);
      await set('s1', 'bench', 0, 2, reps: 6);
      await session('s2', '2026-11-15', 'completed');
      await set('s2', 'bench', 0, 1, reps: 8);
      await session('s_act', '2026-11-18', 'active');
      await set('s_act', 'bench', 0, 1, reps: 12);
      await session('s_ab', '2026-11-19', 'abandoned');
      await set('s_ab', 'bench', 0, 1, reps: 15);

      final all = await q.exerciseSets(uid, 'bench');
      expect(all.map((s) => s.reps), [5, 6, 8]);
      final ex = await q.exerciseSets(uid, 'bench', excludingSessionId: 's2');
      expect(ex.map((s) => s.reps), [5, 6]);
    });

    test('motivationFacts: bu hafta 3 / geçen hafta 2, birincil omuz ve maketle aynı', () async {
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: 'ohp',
              slug: 'ohp',
              nameTr: 'Overhead Press',
              nameEn: 'ohp',
              equipment: 'barbell',
              type: 'strength',
              tracking: 'weight_reps',
              metValue: 5,
              createdAt: ts,
            ),
          );
      await db
          .into(db.exerciseMuscles)
          .insert(
            ExerciseMusclesCompanion.insert(
              exerciseId: 'ohp',
              muscleGroupId: 'm-shoulders',
              role: 'primary',
            ),
          );

      final lastWeek = previousWeeks(window, 1, WeekStartsOn.monday).first;
      await session('lw', '2026-11-11', 'completed', weekKey: lastWeek.weekKey);
      await set('lw', 'ohp', 0, 1, reps: 8, kg: 40);
      await set('lw', 'ohp', 0, 2, reps: 8, kg: 40);

      await session('tw', '2026-11-18', 'active', weekKey: window.weekKey);
      await set('tw', 'ohp', 0, 1, reps: 8, kg: 42.5);
      await set('tw', 'ohp', 0, 2, reps: 8, kg: 42.5);
      await set('tw', 'ohp', 0, 3, reps: 8, kg: 42.5);
      // Bench omuz için ikincil (+0,5 set/set): maketle birebir aynı bölge seti.
      await set('tw', 'bench', 1, 1, reps: 8, kg: 60);
      await set('tw', 'bench', 1, 2, reps: 8, kg: 60);

      final facts = (await q.motivationFacts(
        userId: uid,
        exerciseId: 'ohp',
        thisWeek: window,
        lastWeek: lastWeek,
        goalMoves: const ['handstand'],
      ))!;
      final bodyMap = await q.watchWeek(uid, window).first;

      expect(facts.exerciseName, 'Overhead Press');
      expect(facts.tracking, 'weight_reps');
      expect(facts.equipment, 'barbell');
      expect(facts.region, BodyRegion.shoulders);
      expect(facts.exerciseThisWeek, hasLength(3));
      expect(facts.exerciseLastWeek, hasLength(2));
      expect(facts.regionSetsThisWeek, bodyMap.muscleSets['shoulders']);
      expect(facts.regionSetsThisWeek, 4.0);
      expect(facts.regionSetsLastWeek, 2.0);
      expect(facts.goalMoves, ['handstand']);
      expect(
        await q.motivationFacts(
          userId: uid,
          exerciseId: 'yok',
          thisWeek: window,
          lastWeek: lastWeek,
          goalMoves: const [],
        ),
        isNull,
      );
    });

    test(
      'pazar başlangıçlı hafta: pazar seti sun penceresinde bu hafta, mon\'da geçen hafta',
      () async {
        await session('sun', '2026-11-15', 'completed', weekKey: '2026-11-15');
        await set('sun', 'bench', 0, 1, reps: 8, kg: 60);

        final sunThis = weekWindowForDate('2026-11-18', WeekStartsOn.sunday);
        final sunLast = previousWeeks(sunThis, 1, WeekStartsOn.sunday).first;
        final fSun = (await q.motivationFacts(
          userId: uid,
          exerciseId: 'bench',
          thisWeek: sunThis,
          lastWeek: sunLast,
          goalMoves: const [],
        ))!;
        expect(fSun.exerciseThisWeek, hasLength(1));
        expect(fSun.exerciseLastWeek, isEmpty);

        final monThis = weekWindowForDate('2026-11-18', WeekStartsOn.monday);
        final monLast = previousWeeks(monThis, 1, WeekStartsOn.monday).first;
        final fMon = (await q.motivationFacts(
          userId: uid,
          exerciseId: 'bench',
          thisWeek: monThis,
          lastWeek: monLast,
          goalMoves: const [],
        ))!;
        expect(fMon.exerciseThisWeek, isEmpty);
        expect(fMon.exerciseLastWeek, hasLength(1));
      },
    );

    test('consecutiveWeeks: bu hafta + geçen hafta oturum -> 2', () async {
      final lastWeek = previousWeeks(window, 1, WeekStartsOn.monday).first;
      await session('w0', '2026-11-18', 'active', weekKey: window.weekKey);
      await session('w1', '2026-11-11', 'completed', weekKey: lastWeek.weekKey);
      await session('w_ab', '2026-11-04', 'abandoned', weekKey: '2026-11-02');
      await session('w3', '2026-10-28', 'completed', weekKey: '2026-10-26');

      final facts = (await q.motivationFacts(
        userId: uid,
        exerciseId: 'bench',
        thisWeek: window,
        lastWeek: lastWeek,
        goalMoves: const [],
      ))!;
      expect(facts.consecutiveWeeks, 2);
    });

    test(
      'sessionRecordBreaks: tamamlanan geçmişle hesaplar, kendi oturumunu ve aktifi hariç tutar',
      () async {
        await session('s1', '2026-11-10', 'completed');
        await set('s1', 'bench', 0, 1, reps: 8, kg: 60);
        await set('s1', 'dips', 1, 1, reps: 10, kg: null);
        // Süren ve terk edilen oturumlar geçmişe girmez.
        await session('s_act', '2026-11-12', 'active');
        await set('s_act', 'bench', 0, 1, reps: 8, kg: 100);
        await session('s_ab', '2026-11-13', 'abandoned');
        await set('s_ab', 'dips', 0, 1, reps: 30, kg: null);

        await session('s2', '2026-11-18', 'completed');
        await set('s2', 'bench', 0, 1, reps: 8, kg: 62.5);
        await set('s2', 'bench', 0, 2, reps: 5, kg: 65);
        await set('s2', 'dips', 1, 1, reps: 12, kg: null);
        // İlk kez yapılan hareket rekor sayılmaz.
        await set('s2', 'squat', 2, 1, reps: 5, kg: 80);

        final recs = await q.sessionRecordBreaks('s2');
        expect(recs, hasLength(2));
        expect(recs[0].exerciseId, 'bench');
        expect(recs[0].metric, RecordMetric.weight);
        expect(recs[0].value, 65);
        expect(recs[0].previous, 60);
        expect(recs[1].exerciseId, 'dips');
        expect(recs[1].metric, RecordMetric.reps);
        expect(recs[1].value, 12);
        expect(recs[1].previous, 10);

        // Geçmişi olmayan ilk oturumda rekor dönmez; bilinmeyen oturum da boş döner.
        expect(await q.sessionRecordBreaks('s1'), isEmpty);
        expect(await q.sessionRecordBreaks('yok'), isEmpty);
      },
    );
  });

  group('burnedKcalOn', () {
    Future<void> insertSession(
      String id,
      String date,
      String status, {
      String user = uid,
      int? kcal,
    }) async {
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: id,
              userId: user,
              startedAt: '${date}T10:00:00Z',
              endedAt: Value(status == 'active' ? null : '${date}T11:00:00Z'),
              localDate: date,
              weekKey: '2026-11-16',
              estimatedKcal: Value(kcal),
              status: Value(status),
              createdAt: ts,
              updatedAt: ts,
            ),
          );
    }

    test('yalnız completed oturumların estimatedKcal toplamını döner, null 0 sayılır', () async {
      await insertSession('c1', '2026-11-18', 'completed', kcal: 240);
      await insertSession('c2', '2026-11-18', 'completed', kcal: 180);
      await insertSession('c3', '2026-11-18', 'completed', kcal: null);
      await insertSession('act', '2026-11-18', 'active', kcal: 300);
      await insertSession('ab', '2026-11-18', 'abandoned', kcal: 250);
      await insertSession('otherDay', '2026-11-17', 'completed', kcal: 400);
      await insertSession('otherUser', '2026-11-18', 'completed', user: 'u2', kcal: 500);

      expect(await q.burnedKcalOn(uid, '2026-11-18'), 420.0);
      expect(await q.burnedKcalOn(uid, '2026-11-19'), 0.0);
    });
  });

  group('watchCompletedSessionCount', () {
    test('yalnız ilgili kullanıcı ve yerel gündeki tamamlanan oturumları izler', () async {
      Future<void> insertSession(String id, String date, String status, {String user = uid}) => db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: id,
              userId: user,
              startedAt: '${date}T10:00:00Z',
              endedAt: Value(status == 'active' ? null : '${date}T11:00:00Z'),
              localDate: date,
              weekKey: '2026-11-16',
              status: Value(status),
              createdAt: ts,
              updatedAt: ts,
            ),
          );

      await insertSession('act', '2026-11-18', 'active');
      await insertSession('ab', '2026-11-18', 'abandoned');
      await insertSession('otherDay', '2026-11-17', 'completed');
      await insertSession('otherUser', '2026-11-18', 'completed', user: 'u2');

      expect(await q.watchCompletedSessionCount(uid, '2026-11-18').first, 0);

      final stream = q.watchCompletedSessionCount(uid, '2026-11-18');
      final expectation = expectLater(stream, emitsInOrder([0, 1, 0]));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await insertSession('c1', '2026-11-18', 'completed');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await (db.delete(db.workoutSessions)..where((r) => r.id.equals('c1'))).go();
      await expectation;
    });
  });

  group('watchWeeklyWorkouts', () {
    test('haftalık tamamlanan antrenman sayısını ve günlerini izler', () async {
      await session('old', '2026-11-15', 'completed', weekKey: '2026-11-09');
      await session('act', '2026-11-18', 'active');
      await session('ab', '2026-11-19', 'abandoned');
      await session('w1', '2026-11-16', 'completed');
      await session('w2', '2026-11-18', 'completed');
      await session('w3', '2026-11-18', 'completed');

      final res = await q.watchWeeklyWorkouts(uid, window).first;
      expect(res.sessionCount, 3);
      expect(res.trainedDates, unorderedEquals(['2026-11-16', '2026-11-18']));
    });
  });

  group('lastWorkout', () {
    test('son tamamlanan antrenmanın tarihi, adı, süresi ve rekor sayısını döner', () async {
      expect(await q.lastWorkout(uid), isNull);

      await session('s1', '2026-11-10', 'completed', start: '10:00', name: 'Eski');
      await set('s1', 'bench', 0, 1, reps: 8, kg: 60);

      // Süren ve terk edilenler son tamamlanana girmez.
      await session('s_act', '2026-11-19', 'active', start: '10:00', name: 'Aktif');
      await set('s_act', 'bench', 0, 1, reps: 8, kg: 120);

      // s2: 10:00 - 10:52 (52 dk), bench rekor kırdı (65 > 60).
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 's2',
              userId: uid,
              name: const Value('İtiş'),
              startedAt: '2026-11-18T10:00:00Z',
              endedAt: const Value('2026-11-18T10:52:00Z'),
              localDate: '2026-11-18',
              weekKey: '2026-11-16',
              status: const Value('completed'),
              createdAt: ts,
              updatedAt: ts,
            ),
          );
      await set('s2', 'bench', 0, 1, reps: 8, kg: 65);

      final last = (await q.lastWorkout(uid))!;
      expect(last.sessionId, 's2');
      expect(last.date, '2026-11-18');
      expect(last.name, 'İtiş');
      expect(last.minutes, 52);
      expect(last.records, 1);
    });
  });

  group('goalSessions', () {
    test('tamamlanan oturumları pencereye göre döner, slug/type/birincil bölge ve süre dolar', () async {
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: 'ex-run',
              slug: 'treadmill-run',
              nameTr: 'Koşu Bandı',
              nameEn: 'Treadmill Run',
              equipment: 'machine',
              type: 'cardio',
              tracking: 'duration',
              metValue: 8,
              createdAt: ts,
            ),
          );
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: 'ex-hs',
              slug: 'wall-handstand',
              nameTr: 'Duvarda handstand',
              nameEn: 'Wall Handstand',
              equipment: 'bodyweight',
              type: 'strength',
              tracking: 'duration',
              metValue: 5,
              createdAt: ts,
            ),
          );
      await db
          .into(db.exerciseMuscles)
          .insert(
            ExerciseMusclesCompanion.insert(
              exerciseId: 'ex-hs',
              muscleGroupId: 'm-shoulders',
              role: 'primary',
            ),
          );
      await db
          .into(db.exerciseMuscles)
          .insert(
            ExerciseMusclesCompanion.insert(
              exerciseId: 'ex-hs',
              muscleGroupId: 'm-abs',
              role: 'secondary',
            ),
          );

      // Pencere dışı, aktif, terk edilen ve başka kullanıcı oturumları sayılmaz.
      await session('out', '2026-11-01', 'completed');
      await set('out', 'bench', 0, 1);
      await session('act', '2026-11-18', 'active');
      await set('act', 'bench', 0, 1);
      await session('ab', '2026-11-18', 'abandoned');
      await set('ab', 'bench', 0, 1);
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'other',
              userId: 'u2',
              startedAt: '2026-11-18T10:00:00Z',
              endedAt: const Value('2026-11-18T10:30:00Z'),
              localDate: '2026-11-18',
              weekKey: '2026-11-16',
              status: const Value('completed'),
              createdAt: ts,
              updatedAt: ts,
            ),
          );

      // Geçerli oturum: 50 dk, bench (birincil chest; triceps/shoulders secondary -> dahil değil) +
      // wall-handstand (birincil shoulders; abs secondary -> dahil değil) + koşu (duration).
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'g1',
              userId: uid,
              startedAt: '2026-11-17T10:00:00Z',
              endedAt: const Value('2026-11-17T10:50:00Z'),
              localDate: '2026-11-17',
              weekKey: '2026-11-16',
              status: const Value('completed'),
              createdAt: ts,
              updatedAt: ts,
            ),
          );
      await set('g1', 'bench', 0, 1, reps: 8, kg: 60);
      await db
          .into(db.sessionSets)
          .insert(
            SessionSetsCompanion.insert(
              id: 'g1-hs-1',
              sessionId: 'g1',
              userId: uid,
              exerciseId: 'ex-hs',
              exerciseOrder: 1,
              setIndex: 1,
              durationSeconds: const Value(35),
              completedAt: '2026-11-17T10:20:00Z',
              updatedAt: ts,
            ),
          );
      await db
          .into(db.sessionSets)
          .insert(
            SessionSetsCompanion.insert(
              id: 'g1-run-1',
              sessionId: 'g1',
              userId: uid,
              exerciseId: 'ex-run',
              exerciseOrder: 2,
              setIndex: 1,
              durationSeconds: const Value(900),
              completedAt: '2026-11-17T10:40:00Z',
              updatedAt: ts,
            ),
          );

      // Süresi 4 saati aşan oturum 240 dk ile sınırlanır.
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'g2',
              userId: uid,
              startedAt: '2026-11-19T08:00:00Z',
              endedAt: const Value('2026-11-19T16:00:00Z'),
              localDate: '2026-11-19',
              weekKey: '2026-11-16',
              status: const Value('completed'),
              createdAt: ts,
              updatedAt: ts,
            ),
          );

      final res = await q.goalSessions(uid, window: window);
      expect(res, hasLength(2));

      expect(res[0].date, '2026-11-17');
      expect(res[0].minutes, 50);
      expect(res[0].sets, hasLength(3));
      expect(res[0].sets[0].slug, 'bench');
      expect(res[0].sets[0].type, 'strength');
      expect(res[0].sets[0].regions, [BodyRegion.chest]);
      expect(res[0].sets[0].set.reps, 8);
      expect(res[0].sets[0].set.weightKg, 60);

      expect(res[0].sets[1].slug, 'wall-handstand');
      expect(res[0].sets[1].regions, [BodyRegion.shoulders]);
      expect(res[0].sets[1].set.durationSeconds, 35);

      expect(res[0].sets[2].slug, 'treadmill-run');
      expect(res[0].sets[2].type, 'cardio');
      expect(res[0].sets[2].regions, isEmpty);

      expect(res[1].date, '2026-11-19');
      expect(res[1].minutes, 240);
      expect(res[1].sets, isEmpty);
    });
  });

  group('exerciseNamesBySlugs', () {
    test('katalogdaki slugların Türkçe adını döner, olmayanları atlar', () async {
      final names = await q.exerciseNamesBySlugs(['pushup', 'yok']);
      expect(names, {'pushup': 'Şınav'});
      expect(await q.exerciseNamesBySlugs(const []), isEmpty);
    });
  });

  group('exerciseIdsBySlugs', () {
    test('katalogdaki slugların hareket kimliğini döner, olmayanları atlar', () async {
      await db
          .into(db.exercises)
          .insert(
            ExercisesCompanion.insert(
              id: 'ex-1',
              slug: 'pike-push-up',
              nameTr: 'Pike şınav',
              nameEn: 'Pike Push-Up',
              equipment: 'bodyweight',
              type: 'strength',
              tracking: 'reps',
              metValue: 5,
              createdAt: ts,
            ),
          );
      final ids = await q.exerciseIdsBySlugs(['pike-push-up', 'pushup', 'yok']);
      expect(ids, {'pike-push-up': 'ex-1', 'pushup': 'pushup'});
      expect(await q.exerciseIdsBySlugs(const []), isEmpty);
    });
  });

  group('rankSets', () {
    test('rankSets ignores active sessions', () async {
      // Aralık dışı ve aktif/terk edilen oturumlar gelmemeli.
      await session('before', '2026-11-09', 'completed');
      await set('before', 'bench', 0, 1);
      await session('after', '2026-11-21', 'completed');
      await set('after', 'bench', 0, 1);
      await session('act', '2026-11-18', 'active');
      await set('act', 'squat', 0, 1);
      await session('ab', '2026-11-18', 'abandoned');
      await set('ab', 'dips', 0, 1);

      // Başka kullanıcının tamamlanmış oturumu sayılmamalı.
      await db
          .into(db.workoutSessions)
          .insert(
            WorkoutSessionsCompanion.insert(
              id: 'other-user',
              userId: 'u2',
              startedAt: '2026-11-18T10:00:00Z',
              endedAt: const Value('2026-11-18T11:00:00Z'),
              localDate: '2026-11-18',
              weekKey: '2026-11-16',
              status: const Value('completed'),
              createdAt: ts,
              updatedAt: ts,
            ),
          );
      await db
          .into(db.sessionSets)
          .insert(
            SessionSetsCompanion.insert(
              id: 'other-user-set',
              sessionId: 'other-user',
              userId: 'u2',
              exerciseId: 'bench',
              exerciseOrder: 0,
              setIndex: 1,
              completedAt: '2026-11-18T10:05:00Z',
              updatedAt: ts,
            ),
          );

      // Sınır günleri (from ve to dahil) içindeki tamamlanmış oturumların setleri dönmeli.
      await session('s1', '2026-11-10', 'completed');
      await set('s1', 'bench', 0, 1);
      await set('s1', 'squat', 1, 1);
      await session('s2', '2026-11-20', 'completed');
      await set('s2', 'dips', 0, 1);

      final result = await q.rankSets(uid, from: '2026-11-10', to: '2026-11-20');
      expect(
        result,
        unorderedEquals([
          (day: '2026-11-10', exerciseId: 'bench'),
          (day: '2026-11-10', exerciseId: 'squat'),
          (day: '2026-11-20', exerciseId: 'dips'),
        ]),
      );
      expect(await q.rankSets(uid, from: '2026-12-01', to: '2026-12-10'), isEmpty);
    });
  });

  group('exerciseRegionRoles', () {
    test('exerciseRegionRoles maps primary and secondary regions', () async {
      final roles = await q.exerciseRegionRoles();

      expect(roles['bench']?.primary, {BodyRegion.chest});
      expect(roles['bench']?.secondary, {BodyRegion.arms, BodyRegion.shoulders});

      expect(roles['dips']?.primary, {BodyRegion.arms});
      expect(roles['dips']?.secondary, {BodyRegion.chest});

      expect(roles['squat']?.primary, {BodyRegion.legs});
      expect(roles['squat']?.secondary, isEmpty);
    });
  });
}
