import 'package:rank_engine/rank_engine.dart';
import 'package:test/test.dart';

void main() {
  group('navyBodyFatPct', () {
    test('erkek ölçümü yaklaşık %16.1 döner', () {
      final result = navyBodyFatPct(sex: RankSex.male, heightCm: 180, waistCm: 85, neckCm: 38);
      expect(result, isNotNull);
      expect(result, closeTo(16.1, 0.1));
    });

    test('kadın ölçümü yaklaşık %29.4 döner', () {
      final result = navyBodyFatPct(
        sex: RankSex.female,
        heightCm: 165,
        waistCm: 75,
        neckCm: 33,
        hipCm: 100,
      );
      expect(result, isNotNull);
      expect(result, closeTo(29.4, 0.1));
    });

    test('kadında kalça verilmezse null döner', () {
      final result = navyBodyFatPct(sex: RankSex.female, heightCm: 165, waistCm: 75, neckCm: 33);
      expect(result, isNull);
    });

    test('erkekte boyun bele eşit veya büyükse null döner', () {
      final equalResult = navyBodyFatPct(sex: RankSex.male, heightCm: 180, waistCm: 38, neckCm: 38);
      final greaterResult = navyBodyFatPct(
        sex: RankSex.male,
        heightCm: 180,
        waistCm: 38,
        neckCm: 40,
      );
      expect(equalResult, isNull);
      expect(greaterResult, isNull);
    });

    test('sonuç %60 üstündeyse null döner', () {
      final result = navyBodyFatPct(sex: RankSex.male, heightCm: 150, waistCm: 165, neckCm: 30);
      expect(result, isNull);
    });
  });
}
