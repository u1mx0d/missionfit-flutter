/// Rank motorunun temel tipleri. Flutter'dan ve veritabanından bağımsızdır.
library;

enum RankSex { male, female }

/// Vücut bölgeleri. Sıra hem ekrandaki sıradır hem de "en zayıf bölge" eşitliğini bozar.
enum RankRegion { chest, back, shoulders, arms, core, legs }

/// Ölçüm kaynağı; `name` sunucudaki `source` değeridir.
enum MeasurementSource { tape, manual, device }

/// "YYYY-MM-DD" → UTC gece yarısı.
DateTime rankDay(String isoDate) {
  final p = isoDate.split('-');
  return DateTime.utc(int.parse(p[0]), int.parse(p[1]), int.parse(p[2]));
}

/// [a]'dan [b]'ye gün farkı (ikisi de UTC gece yarısı).
int daysBetween(DateTime a, DateTime b) => (b.difference(a).inHours / 24).round();
