import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/app/auto_task_sync.dart';
import 'package:missionfit/app/profile_controller.dart';
import 'package:missionfit/app/providers.dart';
import 'package:missionfit/app/task_providers.dart';
import 'package:missionfit/app/today_provider.dart';
import 'package:missionfit/app/weight_providers.dart';
import 'package:missionfit/data/db/database.dart';
import 'package:missionfit/domain/dates.dart';
import 'package:missionfit/domain/nutrition.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;

const _uid = 'u1';
const _today = '2026-12-04';
const _yesterday = '2026-12-03';
const _ts = '2026-12-04T09:00:00Z';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(tzdata.initializeTimeZones);

  late AppDatabase db;
  late SharedPreferences sp;
  late DateTime now;
  late ProviderContainer c;

  Future<void> settle() async {
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }

  Future<void> seedProfile({
    int? proteinTargetG = 140,
    String timezone = 'Europe/Istanbul',
    String weekStartsOn = 'monday',
  }) => db
      .into(db.profiles)
      .insertOnConflictUpdate(
        ProfilesCompanion.insert(
          userId: _uid,
          weightKg: const Value(75),
          proteinTargetG: Value(proteinTargetG),
          weekStartsOn: Value(weekStartsOn),
          timezone: Value(timezone),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> seedDefaultTask(String id, String slug, String title) => db
      .into(db.defaultTasks)
      .insert(
        DefaultTasksCompanion.insert(
          id: id,
          slug: slug,
          titleTr: title,
          category: 'hareket',
          createdAt: _ts,
        ),
      );

  Future<void> seedTask(
    String id,
    String title, {
    String? defaultTaskId,
    String startDate = '2026-12-01',
    String repeatRule = '{"type":"daily"}',
    bool isActive = true,
  }) => db
      .into(db.tasks)
      .insert(
        TasksCompanion.insert(
          id: id,
          userId: _uid,
          title: title,
          repeatRule: Value(repeatRule),
          startDate: startDate,
          defaultTaskId: Value(defaultTaskId),
          isActive: Value(isActive),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> seedSession(
    String id,
    LocalDate date, {
    String status = 'completed',
    String userId = _uid,
  }) => db
      .into(db.workoutSessions)
      .insert(
        WorkoutSessionsCompanion.insert(
          id: id,
          userId: userId,
          startedAt: '${date}T10:00:00Z',
          endedAt: Value(status == 'active' ? null : '${date}T11:00:00Z'),
          localDate: date,
          weekKey: '2026-11-30',
          status: Value(status),
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> seedFood(
    String id,
    LocalDate date,
    Meal meal, {
    double protein = 20,
    String userId = _uid,
  }) => db
      .into(db.foodEntries)
      .insert(
        FoodEntriesCompanion.insert(
          id: id,
          userId: userId,
          localDate: date,
          meal: meal.name,
          name: 'Yemek $id',
          amount: 100,
          unit: 'g',
          grams: 100,
          kcal: 200,
          protein: Value(protein),
          loggedAt: '${date}T10:00:00Z',
          createdAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<void> seedCompletion(String id, String taskId, LocalDate date) => db
      .into(db.taskCompletions)
      .insert(
        TaskCompletionsCompanion.insert(
          id: id,
          userId: _uid,
          taskId: taskId,
          localDate: date,
          completedAt: _ts,
          updatedAt: _ts,
        ),
      );

  Future<List<TaskCompletion>> completionsFor(String taskId) =>
      (db.select(db.taskCompletions)..where((r) => r.taskId.equals(taskId))).get();

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    now = DateTime.utc(2026, 12, 4, 9, 0); // İstanbul 12:00
    SharedPreferences.setMockInitialValues({});
    sp = await SharedPreferences.getInstance();
    await seedProfile();
    await seedDefaultTask('dt-workout', 'workout-3x', 'Antrenman yap');
    await seedDefaultTask('dt-meals', 'log-meals', 'Öğünlerini kaydet');
    await seedDefaultTask('dt-protein', 'protein-goal', 'Protein hedefine ulaş');
    await seedDefaultTask('dt-weigh', 'weigh-in', 'Haftalık tartıl');

    c = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        sharedPreferencesProvider.overrideWithValue(sp),
        signedInUserIdProvider.overrideWithValue(_uid),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    c.listen(autoTaskSyncProvider, (_, _) {});
    await settle();
  });

  tearDown(() async {
    c.dispose();
    await db.close();
  });

  group('AutoTaskSync', () {
    test('auto completion written when met', () async {
      await seedTask('t-workout', 'Antrenman yap', defaultTaskId: 'dt-workout');
      await seedTask('t-meals', 'Öğünlerini kaydet', defaultTaskId: 'dt-meals');
      await seedTask('t-protein', 'Protein hedefine ulaş', defaultTaskId: 'dt-protein');
      await settle();

      expect(await db.select(db.taskCompletions).get(), isEmpty);

      // Antrenman bitince t-workout tamamlanır (active sayılmaz).
      await seedSession('s-active', _today, status: 'active');
      await settle();
      expect(await completionsFor('t-workout'), isEmpty);

      await seedSession('s-done', _today, status: 'completed');
      await settle();
      expect((await completionsFor('t-workout')).map((e) => e.localDate), [_today]);

      // Kahvaltı + öğle + atıştırmalık yetmez; akşam eklenince t-meals tamamlanır.
      await seedFood('f1', _today, Meal.breakfast, protein: 40);
      await seedFood('f2', _today, Meal.lunch, protein: 52);
      await seedFood('f3', _today, Meal.snack, protein: 10);
      await settle();
      expect(await completionsFor('t-meals'), isEmpty);
      expect(await completionsFor('t-protein'), isEmpty);

      await seedFood('f4', _today, Meal.dinner, protein: 38); // toplam protein = 140
      await settle();
      expect((await completionsFor('t-meals')).map((e) => e.localDate), [_today]);
      expect((await completionsFor('t-protein')).map((e) => e.localDate), [_today]);
    });

    test('auto completion removed when data reverts', () async {
      await seedTask('t-workout', 'Antrenman yap', defaultTaskId: 'dt-workout');
      await seedTask('t-meals', 'Öğünlerini kaydet', defaultTaskId: 'dt-meals');
      await seedTask('t-protein', 'Protein hedefine ulaş', defaultTaskId: 'dt-protein');
      await seedSession('s1', _today, status: 'completed');
      await seedFood('f1', _today, Meal.breakfast, protein: 50);
      await seedFood('f2', _today, Meal.lunch, protein: 50);
      await seedFood('f3', _today, Meal.dinner, protein: 40);
      await settle();

      expect(await completionsFor('t-workout'), hasLength(1));
      expect(await completionsFor('t-meals'), hasLength(1));
      expect(await completionsFor('t-protein'), hasLength(1));

      // Antrenman ve akşam yemeği silinince tamamlamalar geri alınır.
      await (db.delete(db.workoutSessions)..where((r) => r.id.equals('s1'))).go();
      await (db.delete(db.foodEntries)..where((r) => r.id.equals('f3'))).go();
      await settle();

      expect(await completionsFor('t-workout'), isEmpty);
      expect(await completionsFor('t-meals'), isEmpty);
      expect(await completionsFor('t-protein'), isEmpty);
    });

    test('manual completion of auto task survives revert', () async {
      await seedTask('t-workout', 'Antrenman yap', defaultTaskId: 'dt-workout');
      await settle();

      await AutoTaskSync.markManual(sp, c.read(taskRepositoryProvider), 't-workout', _today);
      await settle();

      expect(sp.getBool(autoTaskManualKey('t-workout', _today)), isTrue);
      expect((await completionsFor('t-workout')).map((e) => e.localDate), [_today]);

      // Antrenman yapılıp sonra silinse bile elle tamamlama korunur.
      await seedSession('s1', _today, status: 'completed');
      await settle();
      await (db.delete(db.workoutSessions)..where((r) => r.id.equals('s1'))).go();
      await settle();

      expect((await completionsFor('t-workout')).map((e) => e.localDate), [_today]);
    });

    test('only today evaluated', () async {
      await seedTask('t-workout', 'Antrenman yap', defaultTaskId: 'dt-workout');
      await seedTask('t-meals', 'Öğünlerini kaydet', defaultTaskId: 'dt-meals');
      // Dün tamamlanmış görünen görev (dün antrenman olmasa da) silinmez.
      await seedCompletion('c-old', 't-workout', _yesterday);
      // Dün 3 öğün girilmiş ama tamamlaması yok; geçmiş gün için tamamlama yazılmaz.
      await seedFood('f-old-1', _yesterday, Meal.breakfast, protein: 50);
      await seedFood('f-old-2', _yesterday, Meal.lunch, protein: 50);
      await seedFood('f-old-3', _yesterday, Meal.dinner, protein: 50);
      // Dün biten antrenman bugünü tamamlamaz.
      await seedSession('s-old', _yesterday, status: 'completed');
      await settle();

      expect((await completionsFor('t-workout')).map((e) => e.localDate), [_yesterday]);
      expect(await completionsFor('t-meals'), isEmpty);
    });

    test('bugün planlı olmayan veya durdurulmuş otomatik görev tamamlanmaz', () async {
      // 2026-12-04 Cuma (isoWeekday == 5); görev yalnızca Pazartesi (1) planlı.
      await seedTask(
        't-mon',
        'Pazartesi antrenmanı',
        defaultTaskId: 'dt-workout',
        repeatRule: '{"type":"weekly","days":[1]}',
      );
      await seedTask(
        't-paused',
        'Durdurulmuş antrenman',
        defaultTaskId: 'dt-workout',
        isActive: false,
      );
      await seedSession('s1', _today, status: 'completed');
      await settle();

      expect(await completionsFor('t-mon'), isEmpty);
      expect(await completionsFor('t-paused'), isEmpty);
    });

    test('weigh-in closes monday occurrence when weighed tuesday', () async {
      // 2026-12-04 Cuma; haftanın Pazartesi günü 2026-11-30, Salı günü 2026-12-01.
      await seedTask(
        't-weigh',
        'Haftalık tartıl',
        defaultTaskId: 'dt-weigh',
        startDate: '2026-11-30',
        repeatRule: '{"type":"weekly","days":[1]}',
      );
      await settle();
      expect(await completionsFor('t-weigh'), isEmpty);

      await c.read(weightRepositoryProvider).log('2026-12-01', 74.5);
      await settle();
      expect((await completionsFor('t-weigh')).map((e) => e.localDate), ['2026-11-30']);
    });

    test('weigh-in reopens when week emptied', () async {
      await seedTask(
        't-weigh',
        'Haftalık tartıl',
        defaultTaskId: 'dt-weigh',
        startDate: '2026-11-30',
        repeatRule: '{"type":"weekly","days":[1]}',
      );
      await c.read(weightRepositoryProvider).log('2026-12-01', 74.5);
      await settle();
      expect((await completionsFor('t-weigh')).map((e) => e.localDate), ['2026-11-30']);

      await c.read(weightRepositoryProvider).delete('2026-12-01');
      await settle();
      expect(await completionsFor('t-weigh'), isEmpty);

      // Elle işaretlenen tamamlama hafta boşaldığında da korunur.
      await AutoTaskSync.markManual(sp, c.read(taskRepositoryProvider), 't-weigh', '2026-11-30');
      await settle();
      await c.read(weightRepositoryProvider).log('2026-12-01', 74.5);
      await settle();
      await c.read(weightRepositoryProvider).delete('2026-12-01');
      await settle();
      expect((await completionsFor('t-weigh')).map((e) => e.localDate), ['2026-11-30']);
    });

    test('weigh-in hafta başlangıcı Pazar seçiliyse Pazar tartısını sayar', () async {
      await seedProfile(weekStartsOn: 'sunday');
      // 2026-12-04 Cuma; Pazar başlangıçlı haftanın başı 2026-11-29 (Pazar).
      await seedTask(
        't-weigh',
        'Haftalık tartıl',
        defaultTaskId: 'dt-weigh',
        startDate: '2026-11-29',
        repeatRule: '{"type":"weekly","days":[7]}',
      );
      await c.read(weightRepositoryProvider).log('2026-11-29', 74.0);
      await settle();
      expect((await completionsFor('t-weigh')).map((e) => e.localDate), ['2026-11-29']);
    });
  });

  group('autoTaskProgressProvider', () {
    test('protein, öğün ve antrenman ilerlemelerini döner; elle/pasif görevde null', () async {
      await seedTask('t-workout', 'Antrenman yap', defaultTaskId: 'dt-workout');
      await seedTask('t-meals', 'Öğünlerini kaydet', defaultTaskId: 'dt-meals');
      await seedTask('t-protein', 'Protein', defaultTaskId: 'dt-protein');
      await seedTask('t-weigh', 'Tartıl', defaultTaskId: 'dt-weigh');
      await seedTask('t-manual', 'Su iç');
      await seedTask('t-paused', 'Pasif', defaultTaskId: 'dt-meals', isActive: false);

      await seedFood('f1', _today, Meal.breakfast, protein: 42);
      await seedFood('f2', _today, Meal.lunch, protein: 50);
      await settle();

      expect(c.read(autoTaskProgressProvider('t-workout')), const AutoProgress(met: false));
      expect(
        c.read(autoTaskProgressProvider('t-meals')),
        const AutoProgress(met: false, value: 2, target: 3, label: '2 / 3 öğün'),
      );
      expect(
        c.read(autoTaskProgressProvider('t-protein')),
        const AutoProgress(met: false, value: 92, target: 140, label: '92 / 140 g'),
      );
      expect(c.read(autoTaskProgressProvider('t-weigh')), const AutoProgress(met: false));

      await c.read(weightRepositoryProvider).log('2026-12-01', 74.2);
      await settle();
      expect(c.read(autoTaskProgressProvider('t-weigh')), const AutoProgress(met: true));

      expect(c.read(autoTaskProgressProvider('t-manual')), isNull);
      expect(c.read(autoTaskProgressProvider('t-paused')), isNull);
      expect(c.read(autoTaskProgressProvider('yok')), isNull);
    });
  });
}
