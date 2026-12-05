/// Tartı eğilimi kuralları (Aşama 5): haftalık ortalama, 30 günlük değişim, amaca göre yön.
/// Saf Dart.
library;

import 'calories.dart';
import 'dates.dart';
import 'week.dart';

class WeightEntry {
  const WeightEntry({required this.date, required this.kg});

  final LocalDate date;
  final double kg;

  @override
  bool operator ==(Object other) => other is WeightEntry && other.date == date && other.kg == kg;

  @override
  int get hashCode => Object.hash(date, kg);
}

/// Son [weeks] haftanın (bu hafta dahil) haftalık ortalamaları; yalnız verisi olan haftalar,
/// eskiden yeniye. Bugünden sonraki kayıtlar yok sayılır.
List<({LocalDate weekStart, double avgKg})> weeklyAverages(
  List<WeightEntry> entries,
  LocalDate today,
  WeekStartsOn start, {
  int weeks = 12,
}) {
  final first = addDays(weekStartOf(today, start), -7 * (weeks - 1));
  final sums = <LocalDate, (double, int)>{};
  for (final x in entries) {
    if (x.date.compareTo(first) < 0 || x.date.compareTo(today) > 0) continue;
    final key = weekStartOf(x.date, start);
    final (s, n) = sums[key] ?? (0.0, 0);
    sums[key] = (s + x.kg, n + 1);
  }
  final keys = sums.keys.toList()..sort();
  return [for (final k in keys) (weekStart: k, avgKg: sums[k]!.$1 / sums[k]!.$2)];
}

/// En yeni kayıt − karşılaştırma kaydı. Karşılaştırma: `today − days` gününde ya da öncesindeki
/// en yeni kayıt; yoksa penceredeki en eski kayıt. Karşılaştırılacak ikinci kayıt yoksa null.
double? changeOverDays(List<WeightEntry> entries, LocalDate today, {int days = 30}) {
  final past = entries.where((x) => x.date.compareTo(today) <= 0).toList()
    ..sort((a, b) => a.date.compareTo(b.date));
  if (past.length < 2) return null;
  final latest = past.last;
  final from = addDays(today, -days);
  WeightEntry? base;
  for (final x in past) {
    if (x.date.compareTo(from) <= 0) base = x;
  }
  base ??= past.first;
  if (identical(base, latest) || base.date == latest.date) return null;
  return latest.kg - base.kg;
}

enum TrendDirection { right, flat, wrong }

/// lose/gain: |değişim| < 0,3 kg → flat; istenen yönde → right; ters → wrong.
/// maintain: |değişim| < 0,5 kg → right; değilse wrong.
TrendDirection? trendDirection(double? changeKg, Goal? goal) {
  if (changeKg == null || goal == null) return null;
  final a = changeKg.abs();
  switch (goal) {
    case Goal.maintain:
      return a < 0.5 ? TrendDirection.right : TrendDirection.wrong;
    case Goal.lose:
    case Goal.gain:
      if (a < 0.3) return TrendDirection.flat;
      final down = changeKg < 0;
      return down == (goal == Goal.lose) ? TrendDirection.right : TrendDirection.wrong;
  }
}

String trendText(TrendDirection d) => switch (d) {
  TrendDirection.right => 'doğru yönde',
  TrendDirection.flat => 'sabit',
  TrendDirection.wrong => 'ters yönde',
};
