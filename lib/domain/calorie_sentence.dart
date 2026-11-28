/// Kalori sekmesi ve Bugün kartı için kural tabanlı konuşan cümle oluşturucu.
///
/// Saf Dart; sayılar `formatInt` ile biçimlendirilir ve `SentencePart(bold: true)`
/// olarak ayrı parça hâlinde döner.
library;

import 'format.dart';
import 'js_math.dart';

/// Konuşan cümlenin biçimlendirilmiş metin parçası.
class SentencePart {
  const SentencePart(this.text, {this.bold = false});

  final String text;
  final bool bold;

  @override
  bool operator ==(Object other) =>
      other is SentencePart && other.text == text && other.bold == bold;

  @override
  int get hashCode => Object.hash(text, bold);

  @override
  String toString() => bold ? 'SentencePart.bold($text)' : 'SentencePart($text)';
}

SentencePart _numPart(num value) => SentencePart(formatInt(value), bold: true);

/// Günlük kalori ve protein durumuna göre tek cümlelik özet parçalarını üretir.
///
/// Kurallar spec §1.2 sırasıyla değerlendirilir (ilk uyan kural seçilir).
List<SentencePart> calorieSentence({
  required bool isToday,
  required double consumed,
  required int? target,
  required double protein,
  required int? proteinTarget,
  required double burned,
  required bool hasEntries,
}) {
  if (!hasEntries) {
    return [SentencePart(isToday ? 'Bugün henüz bir şey girmedin.' : 'Bu gün için kayıt yok.')];
  }

  final consumedInt = consumed.isFinite && consumed > 0 ? jsRound(consumed) : 0;
  final validTarget = target != null && target > 0 ? target : null;

  if (validTarget == null) {
    return [
      SentencePart(isToday ? 'Bugün ' : 'Bu gün '),
      _numPart(consumedInt),
      SentencePart(isToday ? ' kcal aldın.' : ' kcal almışsın.'),
    ];
  }

  final over = consumedInt - validTarget;
  if (over > 0) {
    return [
      const SentencePart('Hedefi '),
      _numPart(over),
      SentencePart(isToday ? ' kcal aştın.' : ' kcal aşmışsın.'),
    ];
  }

  final remaining = validTarget - consumedInt;
  final cleanProtein = protein.isFinite && protein > 0 ? protein : 0.0;
  final validProteinTarget = proteinTarget != null && proteinTarget > 0 ? proteinTarget : null;

  if (isToday &&
      validProteinTarget != null &&
      10 * remaining <= validTarget &&
      cleanProtein < validProteinTarget * 0.8) {
    final missingProtein = validProteinTarget - jsRound(cleanProtein);
    return [
      const SentencePart('Kalorin dolmak üzere, proteinde '),
      _numPart(missingProtein),
      const SentencePart(' g eksik.'),
    ];
  }

  final burnedInt = burned.isFinite && burned > 0 ? jsRound(burned) : 0;
  if (isToday) {
    return [
      const SentencePart('Bugün '),
      _numPart(consumedInt),
      if (burnedInt > 0) ...[
        const SentencePart(' kcal aldın, '),
        _numPart(burnedInt),
        const SentencePart(' kcal yaktın, hedefe '),
      ] else
        const SentencePart(' kcal aldın, hedefe '),
      _numPart(remaining),
      const SentencePart(' kaldı.'),
    ];
  }

  return [
    const SentencePart('Bu gün '),
    _numPart(consumedInt),
    if (burnedInt > 0) ...[
      const SentencePart(' kcal almışsın, '),
      _numPart(burnedInt),
      const SentencePart(' kcal yakmışsın, hedefin '),
    ] else
      const SentencePart(' kcal almışsın, hedefin '),
    _numPart(remaining),
    const SentencePart(' altında.'),
  ];
}
