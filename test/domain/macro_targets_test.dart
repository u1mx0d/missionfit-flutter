import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/domain/macro_targets.dart';

void main() {
  group('autoMacroTargets', () {
    test('80 kg, 2400 kcal, korumada: protein 145, yağ 65, karb 310', () {
      expect(autoMacroTargets(weightKg: 80, calorieTarget: 2400, losing: false), (
        protein: 145,
        carb: 310,
        fat: 65,
      ));
    });

    test('80 kg, 2400 kcal, losing: protein 160, yağ 65, karb 295', () {
      // (2400 - 4*160 - 9*65) / 4 = (2400 - 640 - 585) / 4 = 1175 / 4 = 293,75 → 295
      expect(autoMacroTargets(weightKg: 80, calorieTarget: 2400, losing: true), (
        protein: 160,
        carb: 295,
        fat: 65,
      ));
    });

    test('kilo yoksa protein ve karb null, yağ hedeften hesaplanır', () {
      expect(autoMacroTargets(weightKg: null, calorieTarget: 2400, losing: false), (
        protein: null,
        carb: null,
        fat: 65,
      ));
    });

    test('kalori hedefi yoksa yağ ve karb null, protein kilodan hesaplanır', () {
      expect(autoMacroTargets(weightKg: 80, calorieTarget: null, losing: false), (
        protein: 145,
        carb: null,
        fat: null,
      ));
    });

    test('karb alt sınırı 0', () {
      expect(autoMacroTargets(weightKg: 120, calorieTarget: 1200, losing: true), (
        protein: 240,
        carb: 0,
        fat: 35,
      ));
    });
  });

  group('effectiveMacroTargets', () {
    test('protein elle 150, diğerleri otomatik kalır', () {
      final auto = autoMacroTargets(weightKg: 80, calorieTarget: 2400, losing: false);
      expect(effectiveMacroTargets(auto, protein: 150), (protein: 150, carb: 310, fat: 65));
    });

    test('tümü elle geçersiz kılınabilir', () {
      final auto = autoMacroTargets(weightKg: 80, calorieTarget: 2400, losing: false);
      expect(effectiveMacroTargets(auto, protein: 180, carb: 220, fat: 70), (
        protein: 180,
        carb: 220,
        fat: 70,
      ));
    });
  });

  group('macrosDeviate', () {
    test('hedeften %10 içinde sapma false', () {
      final auto = autoMacroTargets(weightKg: 80, calorieTarget: 2400, losing: false);
      // 4*145 + 4*310 + 9*65 = 2405 (fark 5 <= 240)
      expect(macrosDeviate(auto, 2400), isFalse);
      // 4*150 + 4*375 + 9*60 = 2640 (tam %10 sapma: 240 <= 240)
      expect(macrosDeviate((protein: 150, carb: 375, fat: 60), 2400), isFalse);
    });

    test('hedeften %10 dan fazla sapma true', () {
      // 4*250 + 4*310 + 9*65 = 2825 (fark 425 > 240)
      expect(macrosDeviate((protein: 250, carb: 310, fat: 65), 2400), isTrue);
      // 4*100 + 4*200 + 9*50 = 1650 (fark 750 > 240)
      expect(macrosDeviate((protein: 100, carb: 200, fat: 50), 2400), isTrue);
    });

    test('eksik makro varsa false', () {
      expect(macrosDeviate((protein: null, carb: 310, fat: 65), 2400), isFalse);
    });
  });
}
