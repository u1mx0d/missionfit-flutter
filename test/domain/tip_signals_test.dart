import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/active_workout.dart';
import 'package:missionfit/domain/goal_progress.dart';
import 'package:missionfit/domain/muscle_coverage.dart';
import 'package:missionfit/domain/tip_signals.dart';

int _n = 0;

GoalSet _gs(String slug, List<BodyRegion> regions) => (
  slug: slug,
  type: 'strength',
  regions: regions,
  set: LoggedSet(
    id: 's${_n++}',
    exerciseId: slug,
    exerciseOrder: 0,
    setIndex: 0,
    reps: 8,
    completedAt: DateTime.utc(2026),
  ),
);

GoalSession _session(String date, List<GoalSet> sets) =>
    GoalSession(date: date, sets: sets, minutes: 45);

const _today = '2026-12-05';

void main() {
  test('oturum yoksa tüm sinyaller boş döner', () {
    final s = tipSignalsFrom(const [], _today);
    expect(s.trainedToday, isFalse);
    expect(s.consecutiveTrainingDays, 0);
    for (final r in BodyRegion.values) {
      expect(s.daysSinceRegion[r], isNull);
      expect(s.setsLast7[r], 0.0);
    }
  });

  test('trainedToday ve consecutiveTrainingDays dünden geriye sayılır', () {
    // Bugün (05), dün (04), 03, 02 var; 01 yok; 30 var.
    final withToday = tipSignalsFrom([
      _session('2026-11-30', [
        _gs('bench-press', [BodyRegion.chest]),
      ]),
      _session('2026-12-02', [
        _gs('pull-up', [BodyRegion.back]),
      ]),
      _session('2026-12-03', [
        _gs('back-squat', [BodyRegion.legs]),
      ]),
      _session('2026-12-04', [
        _gs('overhead-press', [BodyRegion.shoulders]),
      ]),
      _session('2026-12-04', [
        _gs('plank', [BodyRegion.core]),
      ]), // aynı gün ikinci oturum
      _session('2026-12-05', [
        _gs('push-up', [BodyRegion.chest]),
      ]),
    ], _today);

    expect(withToday.trainedToday, isTrue);
    expect(withToday.consecutiveTrainingDays, 3);

    // Dün oturum yoksa bugün hariç art arda gün sayısı 0 olur.
    final gapYesterday = tipSignalsFrom([
      _session('2026-12-03', [
        _gs('back-squat', [BodyRegion.legs]),
      ]),
      _session('2026-12-05', [
        _gs('push-up', [BodyRegion.chest]),
      ]),
    ], _today);

    expect(gapYesterday.trainedToday, isTrue);
    expect(gapYesterday.consecutiveTrainingDays, 0);
  });

  test('daysSinceRegion son 14 gündeki en yakın seti döner, bugün 0, eski null', () {
    final s = tipSignalsFrom([
      _session('2026-11-21', [
        _gs('plank', [BodyRegion.core]),
      ]), // 14 gün önce → pencere dışı
      _session('2026-11-22', [
        _gs('back-squat', [BodyRegion.legs]),
      ]), // 13 gün önce → 13
      _session('2026-12-01', [
        _gs('pull-up', [BodyRegion.back]),
      ]), // 4 gün önce
      _session('2026-12-03', [
        _gs('pull-up', [BodyRegion.back]),
      ]), // 2 gün önce (en yakın)
      _session('2026-12-05', [
        _gs('bench-press', [BodyRegion.chest]),
      ]), // bugün → 0
      _session('2026-12-05', const []), // setsiz oturum bölgeyi etkilemez
    ], _today);

    expect(s.daysSinceRegion[BodyRegion.chest], 0);
    expect(s.daysSinceRegion[BodyRegion.back], 2);
    expect(s.daysSinceRegion[BodyRegion.legs], 13);
    expect(s.daysSinceRegion[BodyRegion.core], isNull);
    expect(s.daysSinceRegion[BodyRegion.shoulders], isNull);
    expect(s.daysSinceRegion[BodyRegion.arms], isNull);
  });

  test('setsLast7 son 7 günü (bugün dahil) ve çoklu bölgeyi 1er sayar', () {
    final s = tipSignalsFrom([
      _session('2026-11-28', [
        _gs('bench-press', [BodyRegion.chest]),
      ]), // 7 gün önce → hariç
      _session('2026-11-29', [
        _gs('dips', [BodyRegion.chest, BodyRegion.arms]),
        _gs('dips', [BodyRegion.chest, BodyRegion.arms]),
      ]), // 6 gün önce → dahil (göğüs +2, kol +2)
      _session('2026-12-05', [
        _gs('bench-press', [BodyRegion.chest]),
      ]), // bugün → dahil (göğüs +1)
      _session('2026-12-06', [
        _gs('back-squat', [BodyRegion.legs]),
      ]), // gelecek → yok sayılır
    ], _today);

    expect(s.setsLast7[BodyRegion.chest], 3.0);
    expect(s.setsLast7[BodyRegion.arms], 2.0);
    expect(s.setsLast7[BodyRegion.legs], 0.0);
    expect(s.setsLast7[BodyRegion.back], 0.0);
    expect(s.setsLast7[BodyRegion.shoulders], 0.0);
    expect(s.setsLast7[BodyRegion.core], 0.0);
  });
}
