/// Dinlenme ekranı motivasyon satırı kuralları (Aşama 2b). Saf Dart.
library;

import 'active_workout.dart';
import 'dates.dart';
import 'feedback.dart';
import 'format.dart';
import 'muscle_coverage.dart';
import 'training_style.dart';
import 'units.dart';
import 'weight_step.dart';

/// Hareketin haftalık toplamı: reps → tekrar; duration → saniye; ağırlıklı weight_reps →
/// hacim (kullanıcının biriminde ağırlık × tekrar); ağırlıksız weight_reps → tekrar.
double weeklyTotal(List<LoggedSet> sets, String tracking, String equipment, WeightUnit unit) {
  final weighted = tracksWeight(tracking, equipment);
  var total = 0.0;
  for (final s in sets) {
    if (weighted) {
      final w = s.weightKg;
      final r = s.reps ?? 0;
      if (w != null && w > 0 && r > 0) {
        total += fromKg(w, unit) * r;
      }
    } else if (tracking == 'duration') {
      total += s.durationSeconds ?? 0;
    } else {
      total += s.reps ?? 0;
    }
  }
  return total;
}

/// Bölge → ilgili hedef hareket anahtarları.
const Map<BodyRegion, List<String>> goalMovesByRegion = {
  BodyRegion.shoulders: ['handstand', 'planche', 'shoulders', 'ohp_up'],
  BodyRegion.chest: ['bench_up', 'planche'],
  BodyRegion.back: [
    'first_pullup',
    'muscle_up',
    'front_lever',
    'wider_back',
    'rope_climb',
    'deadlift_up',
  ],
  BodyRegion.arms: ['bigger_arms', 'muscle_up'],
  BodyRegion.core: ['l_sit', 'front_lever', 'get_up'],
  BodyRegion.legs: ['pistol_squat', 'squat_up', 'box_jump', 'run_5k', 'run_10k'],
};

/// Bu haftadan geriye, antrenman yapılmış art arda hafta sayısı (bu hafta dahil; bu hafta
/// yoksa 0). [trainedWeekKeys] haftaların ilk günleri.
int consecutiveWeeks(Set<LocalDate> trainedWeekKeys, LocalDate thisWeekKey) {
  var count = 0;
  var cursor = thisWeekKey;
  while (trainedWeekKeys.contains(cursor)) {
    count++;
    cursor = addDays(cursor, -7);
  }
  return count;
}

class MotivationFacts {
  const MotivationFacts({
    required this.exerciseName,
    required this.tracking,
    required this.equipment,
    required this.exerciseThisWeek,
    required this.exerciseLastWeek,
    this.region,
    this.regionSetsThisWeek = 0,
    this.regionSetsLastWeek = 0,
    this.goalMoves = const [],
    this.consecutiveWeeks = 0,
  });

  final String exerciseName;
  final String tracking;
  final String equipment;
  final List<LoggedSet> exerciseThisWeek;
  final List<LoggedSet> exerciseLastWeek;
  final BodyRegion? region;
  final double regionSetsThisWeek;
  final double regionSetsLastWeek;
  final List<String> goalMoves; // profildeki hedef anahtarları
  final int consecutiveWeeks;
}

String? _goalSuffix(BodyRegion region, List<String> goalMoves) {
  final related = goalMovesByRegion[region];
  if (related == null) return null;
  for (final key in goalMoves) {
    if (related.contains(key)) {
      final label = goalMoveLabels[key];
      if (label != null) return ' · $label hedefin için';
    }
  }
  return null;
}

/// İlk uygun satır; hiçbiri uygun değilse null. Asla olumsuz karşılaştırma döndürmez.
String? motivationLine(MotivationFacts f, WeightUnit unit) {
  // Ekranda tam sayı görüneceği için karşılaştırma yuvarlanmış değerle yapılır
  // ("bu hafta 960, geçen hafta 960" gibi bir satır çıkmasın).
  final thisTotal = weeklyTotal(f.exerciseThisWeek, f.tracking, f.equipment, unit).roundToDouble();
  final lastTotal = weeklyTotal(f.exerciseLastWeek, f.tracking, f.equipment, unit).roundToDouble();
  if (lastTotal > 0 && thisTotal > lastTotal) {
    if (tracksWeight(f.tracking, f.equipment)) {
      final x = formatInt(thisTotal);
      final y = formatInt(lastTotal);
      return '${f.exerciseName}: bu hafta $x ${unit.name}, geçen hafta $y.';
    }
    if (f.tracking == 'duration') {
      final x = formatSeconds(thisTotal.round());
      final y = formatSeconds(lastTotal.round());
      return '${f.exerciseName}: bu hafta $x, geçen hafta $y.';
    }
    final x = formatInt(thisTotal);
    final y = formatInt(lastTotal);
    return '${f.exerciseName}: bu hafta $x tekrar, geçen hafta $y.';
  }

  final region = f.region;
  if (region != null && f.regionSetsLastWeek > 0 && f.regionSetsThisWeek > f.regionSetsLastWeek) {
    final label = regionLabels[region]!;
    final x = formatAmount(f.regionSetsThisWeek);
    final y = formatAmount(f.regionSetsLastWeek);
    final suffix = _goalSuffix(region, f.goalMoves) ?? '';
    return 'Bu hafta $label: $x set, geçen hafta $y$suffix.';
  }

  if (f.consecutiveWeeks >= 2) {
    return '${f.consecutiveWeeks} haftadır her hafta antrenmandasın.';
  }
  return null;
}
