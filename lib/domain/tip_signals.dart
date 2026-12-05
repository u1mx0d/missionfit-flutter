/// "Bugün için" öneri kuralları için oturumlardan türetilen sinyaller. Saf Dart.
library;

import 'dates.dart';
import 'goal_progress.dart';
import 'muscle_coverage.dart';

class TipSignals {
  const TipSignals({
    required this.trainedToday,
    required this.consecutiveTrainingDays,
    required this.daysSinceRegion,
    required this.setsLast7,
  });

  final bool trainedToday;

  /// Bugün hariç, dünden geriye art arda antrenman yapılan gün sayısı.
  final int consecutiveTrainingDays;

  /// Son 14 günde (bugün dahil: 0..13) bölgenin set aldığı en yakın günden bugüne gün;
  /// yoksa null.
  final Map<BodyRegion, int?> daysSinceRegion;

  /// Son 7 günde (bugün dahil: 0..6) bölge başına set sayısı; bir set birden çok bölgeye 1'er sayılır.
  final Map<BodyRegion, double> setsLast7;
}

/// Tamamlanmış [sessions] listesinden [today] tarihine göre öneri sinyallerini hesaplar.
/// [today]'den sonraki tarihli oturumlar yok sayılır.
TipSignals tipSignalsFrom(List<GoalSession> sessions, LocalDate today) {
  final trainedDates = <LocalDate>{};
  final daysSinceRegion = <BodyRegion, int?>{for (final r in BodyRegion.values) r: null};
  final setsLast7 = <BodyRegion, double>{for (final r in BodyRegion.values) r: 0.0};

  for (final session in sessions) {
    final diff = diffDays(session.date, today);
    if (diff < 0) continue;
    trainedDates.add(session.date);

    if (diff >= 14) continue;
    for (final g in session.sets) {
      for (final r in g.regions.toSet()) {
        final current = daysSinceRegion[r];
        if (current == null || diff < current) {
          daysSinceRegion[r] = diff;
        }
        if (diff < 7) {
          setsLast7[r] = setsLast7[r]! + 1;
        }
      }
    }
  }

  var consecutive = 0;
  var cursor = addDays(today, -1);
  while (trainedDates.contains(cursor)) {
    consecutive++;
    cursor = addDays(cursor, -1);
  }

  return TipSignals(
    trainedToday: trainedDates.contains(today),
    consecutiveTrainingDays: consecutive,
    daysSinceRegion: daysSinceRegion,
    setsLast7: setsLast7,
  );
}
