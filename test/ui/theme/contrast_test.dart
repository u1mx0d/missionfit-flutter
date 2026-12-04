import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:missionfit/ui/theme/accents.dart';
import 'package:missionfit/ui/theme/mf_theme.dart';
import 'package:missionfit/ui/theme/tokens.dart'
    show Palette, canliDark, canliLight, monoDark, monoLight;

/// WCAG 2.x göreli parlaklık hesabı (0..1).
double _relativeLuminance(Color c) {
  double linear(double channel) =>
      channel <= 0.03928 ? channel / 12.92 : math.pow((channel + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * linear(c.r) + 0.7152 * linear(c.g) + 0.0722 * linear(c.b);
}

/// WCAG kontrast oranı (1..21).
double contrastRatio(Color a, Color b) {
  final la = _relativeLuminance(a);
  final lb = _relativeLuminance(b);
  return (math.max(la, lb) + 0.05) / (math.min(la, lb) + 0.05);
}

/// WCAG AA: normal yazı ≥ 4.5:1, büyük (≥ 44 px) yazı ≥ 3:1.
/// RN `src/theme/contrast.test.ts` karşılığı; 2 aile × 2 parlaklık × 10 vurgu.
void main() {
  const aa = 4.5;
  final combos = [
    for (final f in ThemeFamily.values)
      for (final b in Brightness.values)
        for (final a in AccentColor.values) (f: f, b: b, a: a),
  ];

  String name(({ThemeFamily f, Brightness b, AccentColor a}) c) =>
      '${c.f.name}/${c.b.name}/${c.a.name}';

  test('yazı renkleri tüm zeminlerde ≥ 4.5', () {
    for (final c in combos) {
      final t = MfTheme.build(c.f, c.b, c.a);
      for (final fg in [t.text, t.textMuted, t.warning, t.danger]) {
        for (final bg in [t.background, t.surface, t.surfaceMuted]) {
          expect(contrastRatio(fg, bg), greaterThanOrEqualTo(aa), reason: '${name(c)} $fg/$bg');
        }
      }
    }
  });

  test('vurgu yazı olarak background ve surface üzerinde ≥ 4.5', () {
    for (final c in combos) {
      final t = MfTheme.build(c.f, c.b, c.a);
      for (final bg in [t.background, t.surface]) {
        expect(contrastRatio(t.accent, bg), greaterThanOrEqualTo(aa), reason: name(c));
      }
    }
  });

  test('vurgu üstündeki yazı (onAccent) ≥ 4.5', () {
    for (final c in combos) {
      final t = MfTheme.build(c.f, c.b, c.a);
      expect(contrastRatio(t.onAccent, t.accent), greaterThanOrEqualTo(aa), reason: name(c));
    }
  });

  test('kalori rakamı (büyük yazı) ≥ 3', () {
    for (final c in combos) {
      final t = MfTheme.build(c.f, c.b, c.a);
      for (final bg in [t.background, t.surface]) {
        expect(contrastRatio(t.kcal, bg), greaterThanOrEqualTo(3), reason: name(c));
      }
    }
  });

  test('success rengi zeminlerde ≥ 3 (simge/grafik)', () {
    for (final c in combos) {
      final t = MfTheme.build(c.f, c.b, c.a);
      expect(contrastRatio(t.success, t.surface), greaterThanOrEqualTo(3), reason: name(c));
    }
  });

  test('textMuted meets 4.5 on background and surface in all themes', () {
    final palettes = <({String name, Palette palette})>[
      (name: 'monoDark', palette: monoDark),
      (name: 'monoLight', palette: monoLight),
      (name: 'canliDark', palette: canliDark),
      (name: 'canliLight', palette: canliLight),
    ];

    for (final entry in palettes) {
      final p = entry.palette;
      final onBg = contrastRatio(p.textMuted, p.background);
      expect(
        onBg,
        greaterThanOrEqualTo(aa),
        reason: '${entry.name} textMuted/background (${onBg.toStringAsFixed(2)})',
      );

      final onSurface = contrastRatio(p.textMuted, p.surface);
      expect(
        onSurface,
        greaterThanOrEqualTo(aa),
        reason: '${entry.name} textMuted/surface (${onSurface.toStringAsFixed(2)})',
      );
    }
  });

  test('macro colors meet 4.5 on background', () {
    for (final f in ThemeFamily.values) {
      for (final b in Brightness.values) {
        final theme = MfTheme.build(f, b, AccentColor.yesil);

        final carbRatio = contrastRatio(theme.macroCarb, theme.background);
        expect(
          carbRatio,
          greaterThanOrEqualTo(aa),
          reason: '${f.name}/${b.name} macroCarb (${carbRatio.toStringAsFixed(2)})',
        );

        final fatRatio = contrastRatio(theme.macroFat, theme.background);
        expect(
          fatRatio,
          greaterThanOrEqualTo(aa),
          reason: '${f.name}/${b.name} macroFat (${fatRatio.toStringAsFixed(2)})',
        );

        // Vurgu rengi (protein) büyük/kalın kullanım eşiği olan 3,0'ı en düşük tonda da geçmeli.
        var minRatio = double.infinity;
        var minAccent = '';
        for (final a in AccentColor.values) {
          final themed = MfTheme.build(f, b, a);
          final r = contrastRatio(themed.macroProtein, themed.background);
          if (r < minRatio) {
            minRatio = r;
            minAccent = a.name;
          }
        }
        expect(
          minRatio,
          greaterThanOrEqualTo(3.0),
          reason:
              '${f.name}/${b.name} min macroProtein ($minAccent: ${minRatio.toStringAsFixed(2)})',
        );
      }
    }
  });

  test('Görevler ekranı vurgu zemin, soluk metin ve 3:1 kenar çiftleri 4 temada geçer', () {
    for (final c in combos) {
      final t = MfTheme.build(c.f, c.b, c.a);

      // Vurgu zemin (Sıradaki kartı ve Bugün tamam özet kartı) üstünde onAccent metin ≥ 4,5.
      expect(
        contrastRatio(t.onAccent, t.accent),
        greaterThanOrEqualTo(aa),
        reason: '${name(c)} onAccent/accent',
      );

      // Soluk metin (meta, grup başlıkları, Bugün ekranı görev satırı) surface üstünde ≥ 4,5.
      expect(
        contrastRatio(t.textMuted, t.surface),
        greaterThanOrEqualTo(aa),
        reason: '${name(c)} textMuted/surface',
      );

      // Görev satırı onay dairesi / kesikli otomatik daire kenarı (t.textMuted, t.surface) ≥ 3,0.
      expect(
        contrastRatio(t.textMuted, t.surface),
        greaterThanOrEqualTo(3.0),
        reason: '${name(c)} checkboxBorder/surface',
      );

      // 7 günlük şeritteki bugün çerçevesi ve otomatik öneri çipi kenarı (t.accent, t.surface) ≥ 3,0.
      expect(
        contrastRatio(t.accent, t.surface),
        greaterThanOrEqualTo(3.0),
        reason: '${name(c)} accentBorder/surface',
      );

      // Sıradaki kartındaki Otomatik rozet kenarı (onAccent %65 alfa) vurgu zemin üstünde ≥ 3,0.
      final badgeBorder = Color.alphaBlend(t.onAccent.withValues(alpha: 0.65), t.accent);
      expect(
        contrastRatio(badgeBorder, t.accent),
        greaterThanOrEqualTo(3.0),
        reason: '${name(c)} nextUpBadgeBorder/accent',
      );
    }
  });
}
