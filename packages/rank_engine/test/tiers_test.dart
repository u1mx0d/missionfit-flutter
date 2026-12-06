import 'package:rank_engine/rank_engine.dart';
import 'package:test/test.dart';

void main() {
  group('TierScore.fromScore', () {
    test('0 puan Bronz III ve %0 ilerleme verir', () {
      final tierScore = TierScore.fromScore(0);
      expect(tierScore.score, 0);
      expect(tierScore.tier, RankTier.bronze);
      expect(tierScore.division, 3);
      expect(tierScore.index, 0);
      expect(tierScore.label, 'Bronz III');
      expect(tierScore.progressInDivision, closeTo(0.0, 1e-9));
    });

    test('99 puan Bronz III ve %99 ilerleme verir', () {
      final tierScore = TierScore.fromScore(99);
      expect(tierScore.score, 99);
      expect(tierScore.tier, RankTier.bronze);
      expect(tierScore.division, 3);
      expect(tierScore.index, 0);
      expect(tierScore.label, 'Bronz III');
      expect(tierScore.progressInDivision, closeTo(0.99, 1e-9));
    });

    test('100 puan Bronz II verir', () {
      final tierScore = TierScore.fromScore(100);
      expect(tierScore.score, 100);
      expect(tierScore.tier, RankTier.bronze);
      expect(tierScore.division, 2);
      expect(tierScore.index, 1);
      expect(tierScore.label, 'Bronz II');
      expect(tierScore.progressInDivision, closeTo(0.0, 1e-9));
    });

    test('599 puan Gümüş I ve %99 ilerleme verir', () {
      final tierScore = TierScore.fromScore(599);
      expect(tierScore.score, 599);
      expect(tierScore.tier, RankTier.silver);
      expect(tierScore.division, 1);
      expect(tierScore.index, 5);
      expect(tierScore.label, 'Gümüş I');
      expect(tierScore.progressInDivision, closeTo(0.99, 1e-9));
    });

    test('750 puan Altın II etiketini verir', () {
      final tierScore = TierScore.fromScore(750);
      expect(tierScore.score, 750);
      expect(tierScore.tier, RankTier.gold);
      expect(tierScore.division, 2);
      expect(tierScore.index, 7);
      expect(tierScore.label, 'Altın II');
      expect(tierScore.progressInDivision, closeTo(0.5, 1e-9));
    });

    test('1399 puan Elmas II verir', () {
      final tierScore = TierScore.fromScore(1399);
      expect(tierScore.score, 1399);
      expect(tierScore.tier, RankTier.diamond);
      expect(tierScore.division, 2);
      expect(tierScore.index, 13);
      expect(tierScore.label, 'Elmas II');
      expect(tierScore.progressInDivision, closeTo(0.99, 1e-9));
    });

    test('1400 puan Elmas I ve %0 ilerleme verir', () {
      final tierScore = TierScore.fromScore(1400);
      expect(tierScore.score, 1400);
      expect(tierScore.tier, RankTier.diamond);
      expect(tierScore.division, 1);
      expect(tierScore.index, 14);
      expect(tierScore.label, 'Elmas I');
      expect(tierScore.progressInDivision, closeTo(0.0, 1e-9));
    });

    test('1500 puan Elmas I ve %100 ilerleme verir', () {
      final tierScore = TierScore.fromScore(1500);
      expect(tierScore.score, 1500);
      expect(tierScore.tier, RankTier.diamond);
      expect(tierScore.division, 1);
      expect(tierScore.index, 14);
      expect(tierScore.label, 'Elmas I');
      expect(tierScore.progressInDivision, closeTo(1.0, 1e-9));
    });

    test('negatif puan 0 olarak kırpılır', () {
      final tierScore = TierScore.fromScore(-5);
      expect(tierScore.score, 0);
      expect(tierScore.tier, RankTier.bronze);
      expect(tierScore.division, 3);
      expect(tierScore.index, 0);
      expect(tierScore.label, 'Bronz III');
      expect(tierScore.progressInDivision, closeTo(0.0, 1e-9));
    });

    test('1500 üstü puan 1500 olarak kırpılır', () {
      final tierScore = TierScore.fromScore(1600);
      expect(tierScore.score, 1500);
      expect(tierScore.tier, RankTier.diamond);
      expect(tierScore.division, 1);
      expect(tierScore.index, 14);
      expect(tierScore.label, 'Elmas I');
      expect(tierScore.progressInDivision, closeTo(1.0, 1e-9));
    });
  });

  group('rankDay ve daysBetween', () {
    test('ISO tarihini UTC gece yarısına çevirir', () {
      expect(rankDay('2026-12-06'), DateTime.utc(2026, 12, 6));
    });

    test('iki gün arasındaki gün farkını hesaplar', () {
      final start = DateTime.utc(2026, 12, 1);
      final end = DateTime.utc(2026, 12, 6);
      expect(daysBetween(start, end), 5);
      expect(daysBetween(end, end), 0);
    });
  });
}
