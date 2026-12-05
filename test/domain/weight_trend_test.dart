import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/calories.dart';
import 'package:missionfit/domain/weight_trend.dart';
import 'package:missionfit/domain/week.dart';
import 'package:missionfit/domain/dates.dart';

WeightEntry e(String d, double kg) => WeightEntry(date: d, kg: kg);

void main() {
  group('weeklyAverages', () {
    test('weekly averages group by week start', () {
      // 2026-11-30 Pazartesi, 2026-12-05 Cumartesi
      final r = weeklyAverages(
        [e('2026-11-24', 80), e('2026-11-30', 79), e('2026-12-03', 78), e('2026-12-05', 78.5)],
        '2026-12-05',
        WeekStartsOn.monday,
      );
      expect(r.length, 2);
      expect(r[0].weekStart, '2026-11-23'); // 24 Kasım Salı → hafta 23 Kasım
      expect(r[0].avgKg, 80);
      expect(r[1].weekStart, '2026-11-30');
      expect(r[1].avgKg, closeTo(78.5, 1e-9));
    });

    test('weekly averages skip empty weeks and cap 12', () {
      final entries = [
        for (var i = 0; i < 20; i++) e(addDays('2026-12-05', -7 * i), 80.0 - i * 0.1),
      ]..removeWhere((x) => x.date == addDays('2026-12-05', -14));
      final r = weeklyAverages(entries, '2026-12-05', WeekStartsOn.monday);
      expect(r.length, 11); // 12 haftalık pencere, biri boş
      expect(r.last.weekStart, '2026-11-30');
      for (var i = 1; i < r.length; i++) {
        expect(r[i].weekStart.compareTo(r[i - 1].weekStart) > 0, isTrue);
      }
    });

    test('weekly averages ignore future entries', () {
      final r = weeklyAverages([e('2026-12-12', 70)], '2026-12-05', WeekStartsOn.monday);
      expect(r, isEmpty);
    });
  });

  group('changeOverDays', () {
    test('change over 30 days', () {
      final c = changeOverDays([
        e('2026-10-20', 80.0),
        e('2026-11-04', 79.6),
        e('2026-11-20', 79.0),
        e('2026-12-05', 78.4),
      ], '2026-12-05');
      // pencere başı 2026-11-05; başında/öncesindeki en yakın kayıt 2026-11-04
      expect(c, closeTo(-1.2, 1e-9));
    });

    test('change null with single entry', () {
      expect(changeOverDays([e('2026-12-01', 78)], '2026-12-05'), isNull);
      expect(changeOverDays([], '2026-12-05'), isNull);
    });

    test('change uses oldest in window when nothing before it', () {
      final c = changeOverDays([e('2026-11-20', 79.0), e('2026-12-05', 78.5)], '2026-12-05');
      expect(c, closeTo(-0.5, 1e-9));
    });
  });

  group('trendDirection', () {
    test('lose', () {
      expect(trendDirection(-1.2, Goal.lose), TrendDirection.right);
      expect(trendDirection(0.8, Goal.lose), TrendDirection.wrong);
      expect(trendDirection(-0.2, Goal.lose), TrendDirection.flat);
    });
    test('gain', () {
      expect(trendDirection(0.6, Goal.gain), TrendDirection.right);
      expect(trendDirection(-0.6, Goal.gain), TrendDirection.wrong);
      expect(trendDirection(0.29, Goal.gain), TrendDirection.flat);
    });
    test('maintain threshold 0.5', () {
      expect(trendDirection(0.4, Goal.maintain), TrendDirection.right);
      expect(trendDirection(-0.6, Goal.maintain), TrendDirection.wrong);
    });
    test('null inputs', () {
      expect(trendDirection(null, Goal.lose), isNull);
      expect(trendDirection(-1, null), isNull);
    });
    test('texts', () {
      expect(trendText(TrendDirection.right), 'doğru yönde');
      expect(trendText(TrendDirection.flat), 'sabit');
      expect(trendText(TrendDirection.wrong), 'ters yönde');
    });
  });
}
