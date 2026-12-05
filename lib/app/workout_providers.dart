import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/workout/workout_queries.dart';
import '../data/workout/workout_repository.dart';
import '../domain/active_workout.dart';
import '../domain/motivation.dart';
import '../domain/progression.dart';
import '../domain/records.dart';
import '../domain/units.dart';
import '../domain/week.dart';
import 'profile_controller.dart';
import 'providers.dart';
import 'today_provider.dart';

// UI katmanı veri katmanını içe aktaramaz; sorgu modelleri buradan açılır.
export '../data/workout/workout_queries.dart'
    show
        ExerciseOption,
        LastWorkoutSummary,
        MuscleGroupOption,
        RecentWorkout,
        SessionSummaryData,
        TemplateExerciseLine,
        TemplateOption,
        WeeklyBodyMap,
        WeeklyWorkouts,
        WorkoutQueries;
export '../data/workout/workout_repository.dart'
    show DiscardedEmpty, Saved, WorkoutFinish, WorkoutRepository;

final workoutRepositoryProvider = Provider<WorkoutRepository>(
  (ref) => WorkoutRepository(ref.watch(databaseProvider), ref.watch(outboxProvider)),
);

final workoutQueriesProvider = Provider<WorkoutQueries>(
  (ref) => WorkoutQueries(ref.watch(databaseProvider)),
);

/// Bu haftanın maketi: profilin hafta başlangıcı ve saat dilimine göre, günün tarihiyle yenilenir.
final weeklyBodyMapProvider = StreamProvider<WeeklyBodyMap>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return Stream.value(WeeklyBodyMap.empty);
  final weekStartsOn =
      ref.watch(profileProvider.select((p) => p.value?.weekStartsOn)) ?? WeekStartsOn.monday;
  final today = ref.watch(todayProvider.select((t) => t.date));
  return ref
      .watch(workoutQueriesProvider)
      .watchWeek(userId, weekWindowForDate(today, weekStartsOn));
});

/// Son 3 tamamlanan antrenman. Bitirme/silme sonrası `ref.invalidate` ile yenilenir.
final recentWorkoutsProvider = FutureProvider<List<RecentWorkout>>((ref) {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(workoutQueriesProvider).recent(userId);
});

/// Bu haftaki tamamlanan antrenman sayısı ve çalışılan günler.
final weeklyWorkoutsProvider = StreamProvider<WeeklyWorkouts>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return Stream.value(WeeklyWorkouts.empty);
  final weekStartsOn =
      ref.watch(profileProvider.select((p) => p.value?.weekStartsOn)) ?? WeekStartsOn.monday;
  final today = ref.watch(todayProvider.select((t) => t.date));
  return ref
      .watch(workoutQueriesProvider)
      .watchWeeklyWorkouts(userId, weekWindowForDate(today, weekStartsOn));
});

/// Antrenman verisi (oturum, set, katalog) her değiştiğinde artan sayaç. Future tabanlı
/// Bugün sağlayıcıları bunu izler: senkron ya da geçmişten silme de onları tazeler.
final workoutDataVersionProvider = StreamProvider<int>((ref) async* {
  var version = 0;
  yield version;
  await for (final _ in ref.watch(workoutQueriesProvider).watchWorkoutDataChanges()) {
    yield ++version;
  }
});

/// En son tamamlanan antrenmanın Bugün satırı özeti (tarih, ad, süre, rekor).
final lastWorkoutProvider = FutureProvider<LastWorkoutSummary?>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return null;
  ref.watch(workoutDataVersionProvider);
  return ref.watch(workoutQueriesProvider).lastWorkout(userId);
});

/// Belirli bir günde (`YYYY-MM-DD`) tamamlanan antrenmanlardan yakılan tahmini toplam kalori.
final burnedKcalProvider = FutureProvider.family<double, String>((ref, localDate) async {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return 0;
  return ref.watch(workoutQueriesProvider).burnedKcalOn(userId, localDate);
});

/// Belirli bir yerel günde (`YYYY-MM-DD`) tamamlanan antrenman oturumu sayısını izler.
final completedSessionCountProvider = StreamProvider.autoDispose.family<int, LocalDate>((
  ref,
  date,
) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return Stream.value(0);
  return ref.watch(workoutQueriesProvider).watchCompletedSessionCount(userId, date);
});

/// Antrenman özeti: oturumun kendisi, yalnızca bu oturumun maketi ve kırılan rekorlar.
typedef WorkoutSummaryView = ({
  SessionSummaryData data,
  WeeklyBodyMap map,
  List<RecordBreak> records,
});

/// Oturum bulunamazsa null.
final workoutSummaryProvider = FutureProvider.autoDispose.family<WorkoutSummaryView?, String>((
  ref,
  sessionId,
) async {
  final q = ref.watch(workoutQueriesProvider);
  final data = await q.sessionSummary(sessionId);
  if (data == null) return null;
  return (
    data: data,
    map: await q.sessionBodyMap(sessionId),
    records: await q.sessionRecordBreaks(sessionId),
  );
});

/// Hareketin adı, takip tipi, ekipmanı ve bölgesi (odak modu şeridi ve başlığı).
final exerciseInfoProvider = FutureProvider.family<ExerciseOption?, String>(
  (ref, exerciseId) async =>
      (await ref.watch(workoutQueriesProvider).exercisesByIds([exerciseId]))[exerciseId],
);

/// Hareketin son tamamlanan antrenmandaki setleri (ön doldurma ve "Geçen sefer").
final lastSessionSetsProvider = FutureProvider.family<List<LoggedSet>, String>((ref, exerciseId) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(workoutQueriesProvider).lastSessionSets(userId, exerciseId);
});

/// Hareketin son iki tamamlanmış antrenmandaki geçmişi (akıllı öneri için).
final exerciseHistoryProvider = FutureProvider.family<ExerciseHistory, String>((ref, exerciseId) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return ExerciseHistory.empty;
  return ref.watch(workoutQueriesProvider).exerciseHistory(userId, exerciseId);
});

/// Hareketin tamamlanmış antrenmanlardaki tüm setleri (kişisel rekor için).
final exerciseSetsProvider = FutureProvider.family<List<LoggedSet>, String>((ref, exerciseId) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(workoutQueriesProvider).exerciseSets(userId, exerciseId);
});

/// Dinlenme ekranı için tek olumlu motivasyon satırı; uygun karşılaştırma yoksa null.
final motivationLineProvider = FutureProvider.autoDispose.family<String?, String>((
  ref,
  exerciseId,
) async {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return null;
  final profile = ref.watch(profileProvider.select((p) => p.value));
  final weekStartsOn = profile?.weekStartsOn ?? WeekStartsOn.monday;
  final unit = profile?.units ?? WeightUnit.kg;
  final goalMoves = profile?.goalMoves ?? const <String>[];
  final today = ref.watch(todayProvider.select((t) => t.date));
  final thisWeek = weekWindowForDate(today, weekStartsOn);
  final lastWeek = previousWeeks(thisWeek, 1, weekStartsOn).first;
  final facts = await ref
      .watch(workoutQueriesProvider)
      .motivationFacts(
        userId: userId,
        exerciseId: exerciseId,
        thisWeek: thisWeek,
        lastWeek: lastWeek,
        goalMoves: goalMoves,
      );
  if (facts == null) return null;
  return motivationLine(facts, unit);
});

/// Kas grupları (slug → ad ve üst bölge); katalog senkronla gelir.
final muscleGroupsProvider = StreamProvider<List<MuscleGroupOption>>(
  (ref) => ref.watch(workoutQueriesProvider).watchMuscleGroups(),
);

/// Hazır programlar (`sortOrder` sırasıyla); katalog senkronla gelince yenilenir.
final workoutTemplatesProvider = StreamProvider<List<TemplateOption>>(
  (ref) => ref.watch(workoutQueriesProvider).watchTemplates(),
);

/// Hazır programın hareket listesi (alt pencerede önizleme için).
final templateExercisesProvider = FutureProvider.autoDispose
    .family<List<TemplateExerciseLine>, String>(
      (ref, templateId) => ref.watch(workoutQueriesProvider).templateExercises(templateId),
    );

/// Kullanıcının son yaptığı hareketler (hareket seçimi varsayılan listesi).
final recentExercisesProvider = FutureProvider.autoDispose<List<ExerciseOption>>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(workoutQueriesProvider).recentExercises(userId);
});

/// Varsayılan dinlenme (sn); hareketin hatırlanan süresi varsa sayaç onu kullanır.
const defaultRestSeconds = 90;

/// Hareket kimliklerinden plan (sıra korunur, katalogda olmayan atlanır). Hedef set: o
/// hareketin son antrenmandaki set sayısı, yoksa 3.
final planForExercisesProvider = Provider<Future<List<PlannedExercise>> Function(List<String>)>((
  ref,
) {
  final q = ref.watch(workoutQueriesProvider);
  final userId = ref.watch(signedInUserIdProvider);
  return (ids) async {
    final info = await q.exercisesByIds(ids);
    final plan = <PlannedExercise>[];
    for (final id in ids.toSet()) {
      final e = info[id];
      if (e == null) continue;
      final last = userId == null ? const <LoggedSet>[] : await q.lastSessionSets(userId, id);
      plan.add(
        PlannedExercise(
          exerciseId: id,
          tracking: e.tracking,
          equipment: e.equipment,
          targetSets: targetSetsFor(lastSessionSetCount: last.isEmpty ? null : last.length),
          restSeconds: defaultRestSeconds,
        ),
      );
    }
    return plan;
  };
});
