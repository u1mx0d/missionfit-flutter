import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/calorie_sentence.dart';

String _plain(List<SentencePart> parts) => parts.map((p) => p.text).join();

void main() {
  group('calorieSentence', () {
    test('kayıt yok: bugün ve geçmiş', () {
      final today = calorieSentence(
        isToday: true,
        consumed: 0,
        target: 2400,
        protein: 0,
        proteinTarget: 160,
        burned: 0,
        hasEntries: false,
      );
      expect(today, const [SentencePart('Bugün henüz bir şey girmedin.')]);

      final past = calorieSentence(
        isToday: false,
        consumed: 0,
        target: 2400,
        protein: 0,
        proteinTarget: 160,
        burned: 0,
        hasEntries: false,
      );
      expect(past, const [SentencePart('Bu gün için kayıt yok.')]);
    });

    test('hedef aşıldı: 120 kcal (bugün ve geçmiş)', () {
      final today = calorieSentence(
        isToday: true,
        consumed: 2520,
        target: 2400,
        protein: 140,
        proteinTarget: 160,
        burned: 300,
        hasEntries: true,
      );
      expect(today, const [
        SentencePart('Hedefi '),
        SentencePart('120', bold: true),
        SentencePart(' kcal aştın.'),
      ]);

      final past = calorieSentence(
        isToday: false,
        consumed: 2520,
        target: 2400,
        protein: 140,
        proteinTarget: 160,
        burned: 0,
        hasEntries: true,
      );
      expect(past, const [
        SentencePart('Hedefi '),
        SentencePart('120', bold: true),
        SentencePart(' kcal aşmışsın.'),
      ]);
    });

    test('kalorin dolmak üzere: kalan 200/2400, protein 100/160', () {
      final parts = calorieSentence(
        isToday: true,
        consumed: 2200,
        target: 2400,
        protein: 100,
        proteinTarget: 160,
        burned: 420,
        hasEntries: true,
      );
      expect(parts, const [
        SentencePart('Kalorin dolmak üzere, proteinde '),
        SentencePart('60', bold: true),
        SentencePart(' g eksik.'),
      ]);
      expect(_plain(parts), 'Kalorin dolmak üzere, proteinde 60 g eksik.');
    });

    test('kalan <= %10 olsa da protein >= %80 ise diğer varyanta düşer', () {
      final parts = calorieSentence(
        isToday: true,
        consumed: 2200,
        target: 2400,
        protein: 128,
        proteinTarget: 160,
        burned: 0,
        hasEntries: true,
      );
      expect(parts, const [
        SentencePart('Bugün '),
        SentencePart('2.200', bold: true),
        SentencePart(' kcal aldın, hedefe '),
        SentencePart('200', bold: true),
        SentencePart(' kaldı.'),
      ]);
    });

    test('diğer: bugün ve geçmiş, binlik ayraçlı sayılar bold', () {
      final today = calorieSentence(
        isToday: true,
        consumed: 1650,
        target: 2400,
        protein: 120,
        proteinTarget: 160,
        burned: 0,
        hasEntries: true,
      );
      expect(today, const [
        SentencePart('Bugün '),
        SentencePart('1.650', bold: true),
        SentencePart(' kcal aldın, hedefe '),
        SentencePart('750', bold: true),
        SentencePart(' kaldı.'),
      ]);

      final past = calorieSentence(
        isToday: false,
        consumed: 1650,
        target: 2400,
        protein: 120,
        proteinTarget: 160,
        burned: 0,
        hasEntries: true,
      );
      expect(past, const [
        SentencePart('Bu gün '),
        SentencePart('1.650', bold: true),
        SentencePart(' kcal almışsın, hedefin '),
        SentencePart('750', bold: true),
        SentencePart(' altında.'),
      ]);
    });

    test('yakılan 420 kcal: yalnız diğer varyantında eklenir', () {
      final today = calorieSentence(
        isToday: true,
        consumed: 1650,
        target: 2400,
        protein: 120,
        proteinTarget: 160,
        burned: 420,
        hasEntries: true,
      );
      expect(today, const [
        SentencePart('Bugün '),
        SentencePart('1.650', bold: true),
        SentencePart(' kcal aldın, '),
        SentencePart('420', bold: true),
        SentencePart(' kcal yaktın, hedefe '),
        SentencePart('750', bold: true),
        SentencePart(' kaldı.'),
      ]);
      expect(_plain(today), 'Bugün 1.650 kcal aldın, 420 kcal yaktın, hedefe 750 kaldı.');
    });

    test('hedef yok: yalnız alınan kcal gösterilir', () {
      final today = calorieSentence(
        isToday: true,
        consumed: 1650,
        target: null,
        protein: 90,
        proteinTarget: null,
        burned: 420,
        hasEntries: true,
      );
      expect(today, const [
        SentencePart('Bugün '),
        SentencePart('1.650', bold: true),
        SentencePart(' kcal aldın.'),
      ]);
    });
  });
}
