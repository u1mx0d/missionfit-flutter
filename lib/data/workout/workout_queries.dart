import 'package:drift/drift.dart';

import '../../domain/active_workout.dart';
import '../../domain/body_map.dart';
import '../../domain/goal_progress.dart';
import '../../domain/motivation.dart';
import '../../domain/muscle_coverage.dart';
import '../../domain/progression.dart';
import '../../domain/records.dart';
import '../../domain/turkish_text.dart';
import '../../domain/week.dart';
import '../../domain/workout_kcal.dart';
import '../../domain/workout_summary.dart';
import '../db/database.dart' hide ExerciseMuscle;

DateTime _utc(String s) => DateTime.parse(s).toUtc();

BodyRegion _region(String s) =>
    BodyRegion.values.firstWhere((r) => r.name == s, orElse: () => BodyRegion.core);

/// Maket verisi (haftalık ya da tek oturum): 14 kas için ağırlıklı set, kademe (0–3) ve son çalışılan gün.
class WeeklyBodyMap {
  const WeeklyBodyMap({
    required this.muscleSets,
    required this.levels,
    required this.lastWorked,
    required this.musclesWorked,
    required this.totalSets,
  });

  static final empty = WeeklyBodyMap(
    muscleSets: {for (final m in bodyMapMuscles) m: 0.0},
    levels: {for (final m in bodyMapMuscles) m: 0},
    lastWorked: {for (final m in bodyMapMuscles) m: null},
    musclesWorked: 0,
    totalSets: 0,
  );

  final Map<String, double> muscleSets;
  final Map<String, int> levels;
  final Map<String, LocalDate?> lastWorked;

  /// 14 maket bölgesinden (kas) bu hafta en az bir ağırlıklı seti olanların sayısı.
  final int musclesWorked;
  final int totalSets;
}

/// Bitmiş (ya da süren) bir oturumun özet verisi.
class SessionSummaryData {
  const SessionSummaryData({
    required this.sessionId,
    required this.name,
    required this.startedAt,
    required this.endedAt,
    required this.estimatedKcal,
    required this.sets,
  });
  final String sessionId;
  final String name;
  final DateTime startedAt;

  /// Süren oturumda null.
  final DateTime? endedAt;

  /// Kilo bilinmiyorsa null (özette kalori gösterilmez).
  final int? estimatedKcal;

  /// Setler (`exerciseOrder`, `setIndex` sırasıyla); katalogda olmayan hareketin MET'i 0.
  final List<SummarySet> sets;
}

class RecentWorkout {
  const RecentWorkout({
    required this.sessionId,
    required this.name,
    required this.startedAt,
    required this.exerciseIds,
    required this.setCount,
  });

  final String sessionId;
  final String name;
  final DateTime startedAt;
  final List<String> exerciseIds;
  final int setCount;
}

/// Bir haftalık penceredeki tamamlanmış antrenman sayısı ve tarihleri.
class WeeklyWorkouts {
  const WeeklyWorkouts({required this.sessionCount, required this.trainedDates});

  static const empty = WeeklyWorkouts(sessionCount: 0, trainedDates: {});

  final int sessionCount;
  final Set<LocalDate> trainedDates;
}

/// En son tamamlanan antrenman oturumunun Bugün kartı özeti.
class LastWorkoutSummary {
  const LastWorkoutSummary({
    required this.sessionId,
    required this.date,
    required this.name,
    required this.minutes,
    required this.records,
  });

  final String sessionId;
  final LocalDate date;
  final String name;
  final int minutes;
  final int records;
}

class ExerciseOption {
  const ExerciseOption({
    required this.id,
    required this.nameTr,
    required this.tracking,
    required this.equipment,
    this.lastDoneAt,
    this.region,
  });

  final String id;
  final String nameTr;
  final String tracking;
  final String equipment;
  final DateTime? lastDoneAt;

  /// Birincil kasın üst bölgesi (yalnızca [WorkoutQueries.exercisesByIds] doldurur).
  final BodyRegion? region;
}

/// Kas grubu: slug, Türkçe adı ve listedeki üst bölgesi.
class MuscleGroupOption {
  const MuscleGroupOption({required this.slug, required this.nameTr, required this.region});
  final String slug;
  final String nameTr;
  final BodyRegion region;
}

/// Hazır program (şablon) özeti.
class TemplateOption {
  const TemplateOption({
    required this.id,
    required this.nameTr,
    required this.description,
    required this.level,
    required this.exerciseCount,
  });
  final String id;
  final String nameTr;
  final String description;
  final String level;
  final int exerciseCount;
}

/// Hazır programdaki tek hareket satırı (önizleme).
class TemplateExerciseLine {
  const TemplateExerciseLine({
    required this.nameTr,
    required this.sets,
    this.reps,
    this.durationSeconds,
  });
  final String nameTr;
  final int sets;
  final int? reps;
  final int? durationSeconds;
}

/// Antrenman sekmesinin okuma sorguları (yazım: `WorkoutRepository`).
class WorkoutQueries {
  WorkoutQueries(this._db);
  final AppDatabase _db;

  /// Sayılan oturumlar: tamamlanan ve süren. Terk edilenler sayılmaz.
  static const _counted = ['completed', 'active'];

  Stream<WeeklyBodyMap> watchWeek(String userId, WeekWindow window) {
    final q =
        _db.select(_db.sessionSets).join([
          innerJoin(
            _db.workoutSessions,
            _db.workoutSessions.id.equalsExp(_db.sessionSets.sessionId),
          ),
        ])..where(
          _db.sessionSets.userId.equals(userId) &
              _db.workoutSessions.status.isIn(_counted) &
              _db.workoutSessions.localDate.isBiggerOrEqualValue(window.start) &
              _db.workoutSessions.localDate.isSmallerOrEqualValue(window.end),
        );
    return q.watch().asyncMap((rows) async {
      final sets = [
        for (final r in rows)
          CoverageSet(r.read(_db.sessionSets.exerciseId)!, r.read(_db.workoutSessions.localDate)!),
      ];
      return _build(sets, window);
    });
  }

  /// Yalnızca bu oturumun maketi: haftalıkla aynı ağırlık (birincil 1, ikincil 0,5) ve
  /// aynı kademeler. Oturum yoksa boş.
  Future<WeeklyBodyMap> sessionBodyMap(String sessionId) async {
    final session = await (_db.select(
      _db.workoutSessions,
    )..where((r) => r.id.equals(sessionId))).getSingleOrNull();
    if (session == null) return WeeklyBodyMap.empty;
    final rows = await (_db.select(
      _db.sessionSets,
    )..where((r) => r.sessionId.equals(sessionId))).get();
    final day = session.localDate;
    return _build([for (final r in rows) CoverageSet(r.exerciseId, day)], _Day(day));
  }

  Future<SessionSummaryData?> sessionSummary(String sessionId) async {
    final session = await (_db.select(
      _db.workoutSessions,
    )..where((r) => r.id.equals(sessionId))).getSingleOrNull();
    if (session == null) return null;
    final rows =
        await (_db.select(_db.sessionSets)
              ..where((r) => r.sessionId.equals(sessionId))
              ..orderBy([
                (r) => OrderingTerm.asc(r.exerciseOrder),
                (r) => OrderingTerm.asc(r.setIndex),
              ]))
            .get();
    final ids = {for (final r in rows) r.exerciseId};
    final metOf = {
      for (final e in await (_db.select(_db.exercises)..where((e) => e.id.isIn(ids))).get())
        e.id: e.metValue,
    };
    final ended = session.endedAt;
    return SessionSummaryData(
      sessionId: session.id,
      name: session.name,
      startedAt: _utc(session.startedAt),
      endedAt: ended == null ? null : _utc(ended),
      estimatedKcal: session.estimatedKcal,
      sets: [
        for (final r in rows)
          SummarySet(
            exerciseId: r.exerciseId,
            met: metOf[r.exerciseId] ?? 0,
            reps: r.reps,
            weightKg: r.weightKg,
            durationSeconds: r.durationSeconds,
          ),
      ],
    );
  }

  /// Tamamlanan oturumlardan [localDate] günü yakılan tahmini toplam kalori (null 0 sayılır).
  Future<double> burnedKcalOn(String userId, String localDate) async {
    final s = _db.workoutSessions;
    final rows =
        await (_db.select(s)..where(
              (r) =>
                  r.userId.equals(userId) &
                  r.localDate.equals(localDate) &
                  r.status.equals('completed'),
            ))
            .get();
    var sum = 0.0;
    for (final r in rows) {
      final kcal = r.estimatedKcal;
      if (kcal != null && kcal > 0) sum += kcal;
    }
    return sum;
  }

  /// [date] yerel gününde kullanıcının tamamlanan antrenman oturumu sayısını izler.
  Stream<int> watchCompletedSessionCount(String userId, LocalDate date) {
    final s = _db.workoutSessions;
    return (_db.select(s)..where(
          (r) => r.userId.equals(userId) & r.localDate.equals(date) & r.status.equals('completed'),
        ))
        .watch()
        .map((rows) => rows.length);
  }

  /// [window] içindeki tamamlanan antrenman sayısını ve günlerini izler.
  Stream<WeeklyWorkouts> watchWeeklyWorkouts(String userId, WeekWindow window) {
    final s = _db.workoutSessions;
    return (_db.select(s)..where(
          (r) =>
              r.userId.equals(userId) &
              r.status.equals('completed') &
              r.localDate.isBiggerOrEqualValue(window.start) &
              r.localDate.isSmallerOrEqualValue(window.end),
        ))
        .watch()
        .map(
          (rows) => WeeklyWorkouts(
            sessionCount: rows.length,
            trainedDates: {for (final r in rows) r.localDate},
          ),
        );
  }

  int _sessionMinutes(WorkoutSession session) {
    final start = _utc(session.startedAt);
    final end = session.endedAt == null ? start : _utc(session.endedAt!);
    final secs = elapsedSeconds(start, end);
    const maxSecs = maxSessionHours * 3600;
    final capped = secs < maxSecs ? secs : maxSecs;
    return (capped / 60).round();
  }

  /// Oturum, set ya da katalog tabloları her değiştiğinde (bitirme, silme, senkron çekme,
  /// katalog yenileme) bir olay yayar. Future tabanlı sağlayıcılar bunu izleyerek tazelenir.
  Stream<void> watchWorkoutDataChanges() => _db.tableUpdates(
    TableUpdateQuery.onAllTables([_db.workoutSessions, _db.sessionSets, _db.exercises]),
  );

  /// En son tamamlanan antrenman oturumu: tarih, ad, süre (dk) ve kırılan rekor sayısı.
  Future<LastWorkoutSummary?> lastWorkout(String userId) async {
    final session =
        await (_db.select(_db.workoutSessions)
              ..where((r) => r.userId.equals(userId) & r.status.equals('completed'))
              ..orderBy([(r) => OrderingTerm.desc(r.startedAt)])
              ..limit(1))
            .getSingleOrNull();
    if (session == null) return null;
    final records = (await sessionRecordBreaks(session.id)).length;
    return LastWorkoutSummary(
      sessionId: session.id,
      date: session.localDate,
      name: session.name,
      minutes: _sessionMinutes(session),
      records: records,
    );
  }

  /// [window] içindeki tamamlanmış oturumları setleri, hareket slug/type ve birincil
  /// kas bölgeleriyle döner (hedef ilerlemesi hesabı için).
  Future<List<GoalSession>> goalSessions(String userId, {required DateRange window}) async {
    final s = _db.workoutSessions;
    final sessions =
        await (_db.select(s)
              ..where(
                (r) =>
                    r.userId.equals(userId) &
                    r.status.equals('completed') &
                    r.localDate.isBiggerOrEqualValue(window.start) &
                    r.localDate.isSmallerOrEqualValue(window.end),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.startedAt)]))
            .get();
    if (sessions.isEmpty) return const [];

    final sessionIds = [for (final se in sessions) se.id];
    final t = _db.sessionSets;
    final setRows =
        await (_db.select(t)
              ..where((r) => r.sessionId.isIn(sessionIds))
              ..orderBy([
                (r) => OrderingTerm.asc(r.exerciseOrder),
                (r) => OrderingTerm.asc(r.setIndex),
              ]))
            .get();

    final exIds = {for (final r in setRows) r.exerciseId};
    final exercisesById = exIds.isEmpty
        ? const <String, Exercise>{}
        : {
            for (final e in await (_db.select(_db.exercises)..where((e) => e.id.isIn(exIds))).get())
              e.id: e,
          };

    final Map<String, List<BodyRegion>> primaryRegionsByExercise;
    if (exIds.isEmpty) {
      primaryRegionsByExercise = const {};
    } else {
      final cat = await _muscleCatalog();
      final regionByMuscle = {for (final m in cat.muscles) m.slug: m.region};
      primaryRegionsByExercise = <String, List<BodyRegion>>{};
      for (final em in cat.exerciseMuscles) {
        if (em.role != MuscleRole.primary || !exIds.contains(em.exerciseId)) continue;
        final region = regionByMuscle[em.muscle];
        if (region == null) continue;
        final list = primaryRegionsByExercise.putIfAbsent(em.exerciseId, () => []);
        if (!list.contains(region)) list.add(region);
      }
    }

    final setsBySession = <String, List<GoalSet>>{};
    for (final r in setRows) {
      final ex = exercisesById[r.exerciseId];
      if (ex == null) continue;
      setsBySession.putIfAbsent(r.sessionId, () => []).add((
        slug: ex.slug,
        type: ex.type,
        regions: primaryRegionsByExercise[ex.id] ?? const <BodyRegion>[],
        set: _logged(r),
      ));
    }

    return [
      for (final se in sessions)
        GoalSession(
          date: se.localDate,
          sets: setsBySession[se.id] ?? const <GoalSet>[],
          minutes: _sessionMinutes(se),
        ),
    ];
  }

  Future<List<Exercise>> _exercisesBySlugs(Iterable<String> slugs) {
    final slugSet = slugs.toSet();
    if (slugSet.isEmpty) return Future.value(const []);
    return (_db.select(_db.exercises)..where((e) => e.slug.isIn(slugSet))).get();
  }

  /// Verilen slug'ların Türkçe adları (katalogda yoksa eşlemede yer almaz).
  Future<Map<String, String>> exerciseNamesBySlugs(Iterable<String> slugs) async => {
    for (final e in await _exercisesBySlugs(slugs)) e.slug: e.nameTr,
  };

  /// Verilen slug'ların hareket kimlikleri (katalogda yoksa eşlemede yer almaz).
  Future<Map<String, String>> exerciseIdsBySlugs(Iterable<String> slugs) async => {
    for (final e in await _exercisesBySlugs(slugs)) e.slug: e.id,
  };

  /// Verilen slug'ların Türkçe adlarını izler (katalog senkronuyla güncellenir).
  Stream<Map<String, String>> watchExerciseNamesBySlugs(Iterable<String> slugs) {
    final slugSet = slugs.toSet();
    if (slugSet.isEmpty) return Stream.value(const {});
    return (_db.select(_db.exercises)..where((e) => e.slug.isIn(slugSet))).watch().map(
      (rows) => {for (final e in rows) e.slug: e.nameTr},
    );
  }

  Future<({List<MuscleInfo> muscles, List<ExerciseMuscle> exerciseMuscles})>
  _muscleCatalog() async {
    final groups = await _db.select(_db.muscleGroups).get();
    final slugById = {for (final g in groups) g.id: g.slug};
    final muscles = [for (final g in groups) MuscleInfo(g.slug, _region(g.bodyRegion))];
    final em = [
      for (final r in await _db.select(_db.exerciseMuscles).get())
        if (slugById[r.muscleGroupId] != null)
          ExerciseMuscle(
            r.exerciseId,
            slugById[r.muscleGroupId]!,
            r.role == 'primary' ? MuscleRole.primary : MuscleRole.secondary,
          ),
    ];
    return (muscles: muscles, exerciseMuscles: em);
  }

  Future<WeeklyBodyMap> _build(List<CoverageSet> sets, DateRange window) async {
    final cat = await _muscleCatalog();
    final cov = muscleCoverage(
      sets: sets,
      exerciseMuscles: cat.exerciseMuscles,
      muscles: cat.muscles,
      window: window,
    );

    final byExercise = indexExerciseMuscles(cat.exerciseMuscles);
    final last = <String, LocalDate>{};
    for (final s in sets) {
      for (final e in byExercise[s.exerciseId] ?? const <ExerciseMuscle>[]) {
        final cur = last[e.muscle];
        if (cur == null || s.localDate.compareTo(cur) > 0) last[e.muscle] = s.localDate;
      }
    }

    final muscleSets = {for (final m in bodyMapMuscles) m: cov.muscles[m]?.sets ?? 0.0};
    return WeeklyBodyMap(
      muscleSets: muscleSets,
      levels: {for (final e in muscleSets.entries) e.key: bodyMapLevel(e.value)},
      lastWorked: {for (final m in bodyMapMuscles) m: last[m]},
      musclesWorked: muscleSets.values.where((v) => v > 0).length,
      totalSets: cov.totalSets,
    );
  }

  LoggedSet _logged(SessionSet r) => LoggedSet(
    id: r.id,
    exerciseId: r.exerciseId,
    exerciseOrder: r.exerciseOrder,
    setIndex: r.setIndex,
    reps: r.reps,
    durationSeconds: r.durationSeconds,
    weightKg: r.weightKg,
    completedAt: _utc(r.completedAt),
  );

  Future<List<WorkoutSession>> _completedExerciseSessions(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
    required int limit,
  }) {
    final s = _db.workoutSessions;
    final t = _db.sessionSets;
    return (_db.select(s)
          ..where(
            (r) =>
                r.userId.equals(userId) &
                r.status.equals('completed') &
                (excludingSessionId == null
                    ? const Constant(true)
                    : r.id.equals(excludingSessionId).not()) &
                r.id.isInQuery(
                  _db.selectOnly(t)
                    ..addColumns([t.sessionId])
                    ..where(t.exerciseId.equals(exerciseId) & t.userId.equals(userId)),
                ),
          )
          ..orderBy([(r) => OrderingTerm.desc(r.startedAt)])
          ..limit(limit))
        .get();
  }

  /// Hareketin en son tamamlanan oturumdaki setleri (`setIndex` sırasıyla).
  Future<List<LoggedSet>> lastSessionSets(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
  }) async {
    final sessions = await _completedExerciseSessions(
      userId,
      exerciseId,
      excludingSessionId: excludingSessionId,
      limit: 1,
    );
    if (sessions.isEmpty) return const [];
    final t = _db.sessionSets;
    final rows =
        await (_db.select(t)
              ..where(
                (r) => r.sessionId.equals(sessions.first.id) & r.exerciseId.equals(exerciseId),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.setIndex)]))
            .get();
    return [for (final r in rows) _logged(r)];
  }

  Future<List<RecentWorkout>> recent(String userId, {int limit = 3}) async {
    final sessions =
        await (_db.select(_db.workoutSessions)
              ..where((r) => r.userId.equals(userId) & r.status.equals('completed'))
              ..orderBy([(r) => OrderingTerm.desc(r.startedAt)])
              ..limit(limit))
            .get();
    if (sessions.isEmpty) return const [];
    final sets =
        await (_db.select(_db.sessionSets)
              ..where((r) => r.sessionId.isIn(sessions.map((e) => e.id)))
              ..orderBy([(r) => OrderingTerm.asc(r.exerciseOrder)]))
            .get();
    return [
      for (final se in sessions)
        () {
          final mine = sets.where((x) => x.sessionId == se.id).toList();
          return RecentWorkout(
            sessionId: se.id,
            name: se.name,
            startedAt: _utc(se.startedAt),
            exerciseIds: [
              ...{for (final x in mine) x.exerciseId},
            ],
            setCount: mine.length,
          );
        }(),
    ];
  }

  Future<Map<String, DateTime>> _lastDone(String userId) async {
    final rows = await (_db.select(_db.sessionSets)..where((r) => r.userId.equals(userId))).get();
    final out = <String, DateTime>{};
    for (final r in rows) {
      final t = _utc(r.completedAt);
      final cur = out[r.exerciseId];
      if (cur == null || t.isAfter(cur)) out[r.exerciseId] = t;
    }
    return out;
  }

  ExerciseOption _option(Exercise e, Map<String, DateTime> done) => ExerciseOption(
    id: e.id,
    nameTr: e.nameTr,
    tracking: e.tracking,
    equipment: e.equipment,
    lastDoneAt: done[e.id],
  );

  /// Önce kullanıcının yaptıkları (son yapılan başta), sonra katalog (ada göre).
  Future<List<ExerciseOption>> exercisesForRegion(String userId, BodyRegion region) async {
    final groupIds = (await (_db.select(
      _db.muscleGroups,
    )..where((g) => g.bodyRegion.equals(region.name))).get()).map((g) => g.id).toList();
    final links = await (_db.select(
      _db.exerciseMuscles,
    )..where((r) => r.muscleGroupId.isIn(groupIds))).get();
    final primaryIds = {
      for (final r in links)
        if (r.role == 'primary') r.exerciseId,
    };
    final exIds = {for (final r in links) r.exerciseId};
    final exercises = await (_db.select(
      _db.exercises,
    )..where((e) => e.id.isIn(exIds) & e.isActive.equals(true))).get();
    final done = await _lastDone(userId);
    final opts = [for (final e in exercises) _option(e, done)];
    opts.sort((a, b) {
      final da = a.lastDoneAt, db = b.lastDoneAt;
      if (da != null && db != null) return db.compareTo(da);
      if (da != null) return -1;
      if (db != null) return 1;
      final pa = primaryIds.contains(a.id), pb = primaryIds.contains(b.id);
      if (pa != pb) return pa ? -1 : 1;
      return turkishKey(a.nameTr).compareTo(turkishKey(b.nameTr));
    });
    return opts;
  }

  Future<List<ExerciseOption>> searchExercises(String query) async {
    final key = turkishKey(query);
    final all =
        await (_db.select(_db.exercises)
              ..where((e) => e.isActive.equals(true))
              ..orderBy([(e) => OrderingTerm.asc(e.nameTr)]))
            .get();
    return [
      for (final e in all)
        if (turkishKey(e.nameTr).contains(key) || turkishKey(e.nameEn).contains(key))
          _option(e, const {}),
    ];
  }

  /// Kullanıcının son yaptığı hareketler (son yapılma tarihine göre azalan).
  Future<List<ExerciseOption>> recentExercises(String userId, {int limit = 15}) async {
    if (limit <= 0) return const [];
    final done = await _lastDone(userId);
    if (done.isEmpty) return const [];
    final ordered = done.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
    final info = await exercisesByIds([for (final e in ordered) e.key]);
    final out = <ExerciseOption>[];
    for (final e in ordered) {
      final opt = info[e.key];
      if (opt == null) continue;
      out.add(
        ExerciseOption(
          id: opt.id,
          nameTr: opt.nameTr,
          tracking: opt.tracking,
          equipment: opt.equipment,
          lastDoneAt: e.value,
          region: opt.region,
        ),
      );
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Verilen hareketler (aktif olmayanlar da): ad, takip, ekipman ve birincil kasın bölgesi.
  Future<Map<String, ExerciseOption>> exercisesByIds(Iterable<String> ids) async {
    final idList = ids.toSet();
    if (idList.isEmpty) return const {};
    final exercises = await (_db.select(_db.exercises)..where((e) => e.id.isIn(idList))).get();
    final em = _db.exerciseMuscles;
    final mg = _db.muscleGroups;
    final rows = await (_db.select(em).join([
      innerJoin(mg, mg.id.equalsExp(em.muscleGroupId)),
    ])..where(em.exerciseId.isIn(idList) & em.role.equals('primary'))).get();
    final regionOf = <String, BodyRegion>{};
    for (final r in rows) {
      regionOf.putIfAbsent(r.read(em.exerciseId)!, () => _region(r.read(mg.bodyRegion)!));
    }
    return {
      for (final e in exercises)
        e.id: ExerciseOption(
          id: e.id,
          nameTr: e.nameTr,
          tracking: e.tracking,
          equipment: e.equipment,
          region: regionOf[e.id],
        ),
    };
  }

  Future<List<PlannedExercise>> templatePlan(String templateId) async {
    final te = _db.workoutTemplateExercises;
    final rows =
        await (_db.select(te).join([
                innerJoin(_db.exercises, _db.exercises.id.equalsExp(te.exerciseId)),
              ])
              ..where(te.templateId.equals(templateId))
              ..orderBy([OrderingTerm.asc(te.orderIndex)]))
            .get();
    return [
      for (final r in rows)
        PlannedExercise(
          exerciseId: r.read(te.exerciseId)!,
          tracking: r.read(_db.exercises.tracking)!,
          equipment: r.read(_db.exercises.equipment)!,
          targetSets: r.read(te.sets)!,
          restSeconds: r.read(te.restSeconds)!,
        ),
    ];
  }

  /// Programın hareketleri (`orderIndex` sırasıyla), katalog adlarıyla.
  Future<List<TemplateExerciseLine>> templateExercises(String templateId) async {
    final te = _db.workoutTemplateExercises;
    final rows =
        await (_db.select(te).join([
                innerJoin(_db.exercises, _db.exercises.id.equalsExp(te.exerciseId)),
              ])
              ..where(te.templateId.equals(templateId))
              ..orderBy([OrderingTerm.asc(te.orderIndex)]))
            .get();
    return [
      for (final r in rows)
        TemplateExerciseLine(
          nameTr: r.read(_db.exercises.nameTr)!,
          sets: r.read(te.sets)!,
          reps: r.read(te.reps),
          durationSeconds: r.read(te.durationSeconds),
        ),
    ];
  }

  /// Kas grupları (`sortOrder` sırasıyla); katalog senkronla gelince yeniden yayar.
  Stream<List<MuscleGroupOption>> watchMuscleGroups() =>
      (_db.select(_db.muscleGroups)..orderBy([(g) => OrderingTerm.asc(g.sortOrder)])).watch().map(
        (rows) => [
          for (final g in rows)
            MuscleGroupOption(slug: g.slug, nameTr: g.nameTr, region: _region(g.bodyRegion)),
        ],
      );

  /// Hazır programlar (`sortOrder` sırasıyla) ve hareket sayıları; şablon ya da hareket
  /// satırları senkronla gelince yeniden yayar.
  Stream<List<TemplateOption>> watchTemplates() {
    final t = _db.workoutTemplates;
    final te = _db.workoutTemplateExercises;
    final q = _db.select(t).join([leftOuterJoin(te, te.templateId.equalsExp(t.id))])
      ..orderBy([OrderingTerm.asc(t.sortOrder)]);
    return q.watch().map((rows) {
      final order = <String, WorkoutTemplate>{};
      final counts = <String, int>{};
      for (final r in rows) {
        final tpl = r.readTable(t);
        order.putIfAbsent(tpl.id, () => tpl);
        if (r.readTableOrNull(te) != null) counts[tpl.id] = (counts[tpl.id] ?? 0) + 1;
      }
      return [
        for (final tpl in order.values)
          TemplateOption(
            id: tpl.id,
            nameTr: tpl.nameTr,
            description: tpl.description,
            level: tpl.level,
            exerciseCount: counts[tpl.id] ?? 0,
          ),
      ];
    });
  }

  /// Hareketin son iki tamamlanmış oturumu (`startedAt` azalan). [excludingSessionId] hariç.
  Future<ExerciseHistory> exerciseHistory(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
  }) async {
    final sessions = await _completedExerciseSessions(
      userId,
      exerciseId,
      excludingSessionId: excludingSessionId,
      limit: 2,
    );
    if (sessions.isEmpty) return ExerciseHistory.empty;
    final latest = sessions[0];
    final prev = sessions.length > 1 ? sessions[1] : null;
    final t = _db.sessionSets;
    final rows =
        await (_db.select(t)
              ..where(
                (r) =>
                    r.sessionId.isIn([for (final se in sessions) se.id]) &
                    r.exerciseId.equals(exerciseId),
              )
              ..orderBy([(r) => OrderingTerm.asc(r.setIndex)]))
            .get();
    return ExerciseHistory(
      last: [
        for (final r in rows)
          if (r.sessionId == latest.id) _logged(r),
      ],
      previous: prev == null
          ? const []
          : [
              for (final r in rows)
                if (r.sessionId == prev.id) _logged(r),
            ],
      lastAt: _utc(latest.startedAt),
    );
  }

  /// Hareketin tamamlanmış oturumlardaki tüm setleri (rekor için). [excludingSessionId] hariç.
  Future<List<LoggedSet>> exerciseSets(
    String userId,
    String exerciseId, {
    String? excludingSessionId,
  }) async {
    final s = _db.workoutSessions;
    final t = _db.sessionSets;
    final rows =
        await (_db.select(t).join([innerJoin(s, s.id.equalsExp(t.sessionId))])
              ..where(
                t.userId.equals(userId) &
                    t.exerciseId.equals(exerciseId) &
                    s.userId.equals(userId) &
                    s.status.equals('completed') &
                    (excludingSessionId == null
                        ? const Constant(true)
                        : s.id.equals(excludingSessionId).not()),
              )
              ..orderBy([OrderingTerm.asc(s.startedAt), OrderingTerm.asc(t.setIndex)]))
            .get();
    return [for (final r in rows) _logged(r.readTable(t))];
  }

  /// Kaydedilmiş bir oturumda kırılan kişisel rekorlar (`exerciseOrder` sırasıyla).
  Future<List<RecordBreak>> sessionRecordBreaks(String sessionId) async {
    final session = await (_db.select(
      _db.workoutSessions,
    )..where((r) => r.id.equals(sessionId))).getSingleOrNull();
    if (session == null) return const [];
    final rows =
        await (_db.select(_db.sessionSets)
              ..where((r) => r.sessionId.equals(sessionId))
              ..orderBy([
                (r) => OrderingTerm.asc(r.exerciseOrder),
                (r) => OrderingTerm.asc(r.setIndex),
              ]))
            .get();
    if (rows.isEmpty) return const [];
    final sets = [for (final r in rows) _logged(r)];
    final ids = {for (final s in sets) s.exerciseId};
    final catalog = await exercisesByIds(ids);
    final history = <String, List<LoggedSet>>{};
    final metrics = <String, RecordMetric>{};
    for (final id in ids) {
      final ex = catalog[id];
      if (ex == null) continue;
      metrics[id] = recordMetricFor(ex.tracking, ex.equipment);
      history[id] = await exerciseSets(session.userId, id, excludingSessionId: sessionId);
    }
    return sessionRecords(sessionSets: sets, historyByExercise: history, metricByExercise: metrics);
  }

  /// Dinlenme satırı için ham bilgiler. Sayılan oturumlar `_counted` (tamamlanan + süren).
  Future<MotivationFacts?> motivationFacts({
    required String userId,
    required String exerciseId,
    required WeekWindow thisWeek,
    required WeekWindow lastWeek,
    required List<String> goalMoves,
  }) async {
    final info = (await exercisesByIds([exerciseId]))[exerciseId];
    if (info == null) return null;

    final s = _db.workoutSessions;
    final t = _db.sessionSets;
    final inThisWeek =
        s.localDate.isBiggerOrEqualValue(thisWeek.start) &
        s.localDate.isSmallerOrEqualValue(thisWeek.end);
    final inLastWeek =
        s.localDate.isBiggerOrEqualValue(lastWeek.start) &
        s.localDate.isSmallerOrEqualValue(lastWeek.end);
    final rows =
        await (_db.select(t).join([innerJoin(s, s.id.equalsExp(t.sessionId))])
              ..where(
                t.userId.equals(userId) &
                    s.userId.equals(userId) &
                    s.status.isIn(_counted) &
                    (inThisWeek | inLastWeek),
              )
              ..orderBy([OrderingTerm.asc(s.startedAt), OrderingTerm.asc(t.setIndex)]))
            .get();

    final exerciseThisWeek = <LoggedSet>[];
    final exerciseLastWeek = <LoggedSet>[];
    final coverageSets = <CoverageSet>[];
    for (final r in rows) {
      final row = r.readTable(t);
      final day = r.read(s.localDate)!;
      coverageSets.add(CoverageSet(row.exerciseId, day));
      if (row.exerciseId != exerciseId) continue;
      if (isInWindow(day, thisWeek)) exerciseThisWeek.add(_logged(row));
      if (isInWindow(day, lastWeek)) exerciseLastWeek.add(_logged(row));
    }

    var regionThis = 0.0;
    var regionLast = 0.0;
    final region = info.region;
    if (region != null) {
      final cat = await _muscleCatalog();
      double regionSets(WeekWindow w) =>
          muscleCoverage(
            sets: coverageSets,
            exerciseMuscles: cat.exerciseMuscles,
            muscles: cat.muscles,
            window: w,
          ).regions[region]?.sets ??
          0.0;
      regionThis = regionSets(thisWeek);
      regionLast = regionSets(lastWeek);
    }

    final weekKeyRows =
        await (_db.selectOnly(s, distinct: true)
              ..addColumns([s.weekKey])
              ..where(s.userId.equals(userId) & s.status.isIn(_counted)))
            .get();
    final trainedWeeks = {for (final r in weekKeyRows) r.read(s.weekKey)!};

    return MotivationFacts(
      exerciseName: info.nameTr,
      tracking: info.tracking,
      equipment: info.equipment,
      exerciseThisWeek: exerciseThisWeek,
      exerciseLastWeek: exerciseLastWeek,
      region: region,
      regionSetsThisWeek: regionThis,
      regionSetsLastWeek: regionLast,
      goalMoves: goalMoves,
      consecutiveWeeks: consecutiveWeeks(trainedWeeks, thisWeek.weekKey),
    );
  }

  /// Rank hesabı için `[from, to]` aralığındaki tamamlanmış oturumların setleri.
  Future<List<({LocalDate day, String exerciseId})>> rankSets(
    String userId, {
    required LocalDate from,
    required LocalDate to,
  }) async {
    final s = _db.workoutSessions;
    final t = _db.sessionSets;
    final rows =
        await (_db.select(t).join([innerJoin(s, s.id.equalsExp(t.sessionId))])..where(
              t.userId.equals(userId) &
                  s.userId.equals(userId) &
                  s.status.equals('completed') &
                  s.localDate.isBiggerOrEqualValue(from) &
                  s.localDate.isSmallerOrEqualValue(to),
            ))
            .get();
    return [for (final r in rows) (day: r.read(s.localDate)!, exerciseId: r.read(t.exerciseId)!)];
  }

  /// Katalogdaki her hareketin birincil ve ikincil kas bölgeleri.
  /// Aynı bölge hem birincil hem ikincil kaslarda yer alıyorsa yalnızca birincilde tutulur.
  Future<Map<String, ({Set<BodyRegion> primary, Set<BodyRegion> secondary})>>
  exerciseRegionRoles() async {
    final cat = await _muscleCatalog();
    final regionByMuscle = {for (final m in cat.muscles) m.slug: m.region};
    final primary = <String, Set<BodyRegion>>{};
    final secondary = <String, Set<BodyRegion>>{};
    for (final em in cat.exerciseMuscles) {
      final region = regionByMuscle[em.muscle];
      if (region == null) continue;
      final target = em.role == MuscleRole.primary ? primary : secondary;
      (target[em.exerciseId] ??= <BodyRegion>{}).add(region);
    }
    final ids = {...primary.keys, ...secondary.keys};
    return {
      for (final id in ids)
        id: (
          primary: primary[id] ?? const <BodyRegion>{},
          secondary: (secondary[id] ?? const <BodyRegion>{}).difference(
            primary[id] ?? const <BodyRegion>{},
          ),
        ),
    };
  }
}

/// Tek günlük pencere (oturum maketi).
class _Day implements DateRange {
  const _Day(this.start);
  @override
  final LocalDate start;
  @override
  LocalDate get end => start;
}
