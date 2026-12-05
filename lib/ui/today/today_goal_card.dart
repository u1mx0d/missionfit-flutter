import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/goal_providers.dart';
import '../../app/profile_controller.dart';
import '../../domain/format.dart';
import '../../domain/training_style.dart';
import '../../domain/turkish_text.dart';
import '../../domain/units.dart';
import '../components/dot_grid.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';
import 'goal_bars_painter.dart';

String _metricLabel(GoalMetric m) => switch (m) {
  GoalMetric.maxReps => 'en çok tekrar',
  GoalMetric.maxHoldSeconds => 'en uzun tutuş',
  GoalMetric.est1rmKg => 'tahmini 1RM',
  GoalMetric.weeklySets => 'haftalık set',
  GoalMetric.maxWeightKg => 'en ağır ağırlık',
  GoalMetric.longestMinutes => 'en uzun süre',
  GoalMetric.weeklyMinutes => 'haftalık dakika',
  GoalMetric.weeklySessions => 'haftalık antrenman',
};

({String number, String? unitLabel}) _splitBestValue(GoalMetric m, double v, WeightUnit unit) =>
    switch (m) {
      GoalMetric.maxReps => (number: '${v.round()}', unitLabel: 'tekrar'),
      GoalMetric.maxHoldSeconds =>
        v >= 60
            ? (number: formatSeconds(v.round()), unitLabel: null)
            : (number: '${v.round()}', unitLabel: 'sn'),
      GoalMetric.est1rmKg ||
      GoalMetric.maxWeightKg => (number: formatAmount(fromKg(v, unit)), unitLabel: unit.name),
      GoalMetric.weeklySets => (number: '${v.round()}', unitLabel: 'set'),
      GoalMetric.longestMinutes ||
      GoalMetric.weeklyMinutes => (number: '${v.round()}', unitLabel: 'dk'),
      GoalMetric.weeklySessions => (number: '${v.round()}', unitLabel: 'antrenman'),
    };

String _changeText(GoalMetric m, double change, WeightUnit unit) {
  final isWeight = m == GoalMetric.est1rmKg || m == GoalMetric.maxWeightKg;
  final absDisplay = isWeight ? fromKg(change.abs(), unit) : change.abs();
  final zero = isWeight ? absDisplay == 0 : change.round() == 0;
  final sign = zero ? '' : (change < 0 ? '\u2212' : '+');
  return '8 haftada $sign${goalValueText(m, change.abs(), unit)}';
}

/// Bugün ekranı Gidişat bölümü Hedef hareket kartı: profildeki hedefler çip olarak,
/// seçili hedefin 8 haftalık en iyi sütun grafiği, değişim ve sıradaki basamak.
class TodayGoalCard extends ConsumerWidget {
  const TodayGoalCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final profile = ref.watch(profileProvider).value;
    final unit = profile?.units ?? WeightUnit.kg;
    final goalMoves = profile?.goalMoves ?? const <String>[];
    final selected = ref.watch(selectedGoalProvider);

    final header = Text(
      mono ? turkishUpper('Hedef hareket') : 'Hedef hareket',
      style: TextStyle(
        color: t.textMuted,
        fontSize: mono ? 12 : 13,
        fontWeight: FontWeight.w600,
        letterSpacing: mono ? 1.6 : 0.2,
      ),
    );

    if (goalMoves.isEmpty || selected == null) {
      return MfCard(
        key: const Key('today-goal-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 12),
            Text(
              'Hedef hareket seçersen ilerlemeni burada görürsün.',
              style: TextStyle(color: t.textMuted, fontSize: 14),
            ),
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const Key('goal-choose-button'),
                onPressed: () => GoRouter.maybeOf(context)?.push('/profil/tarz'),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  foregroundColor: t.accent,
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Hedef seç', style: TextStyle(fontWeight: FontWeight.w600)),
                    SizedBox(width: 4),
                    Icon(Icons.arrow_forward, size: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      );
    }

    final chips = SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < goalMoves.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            _GoalChip(
              key: Key('goal-chip-${goalMoves[i]}'),
              label: goalMoveLabels[goalMoves[i]] ?? goalMoves[i],
              selected: goalMoves[i] == selected,
              onTap: () => ref.read(selectedGoalProvider.notifier).select(goalMoves[i]),
            ),
          ],
        ],
      ),
    );

    final progressAsync = ref.watch(goalProgressProvider(selected));
    final namesAsync = ref.watch(goalExerciseNamesProvider);

    if (progressAsync.hasError && !progressAsync.hasValue) {
      return MfCard(
        key: const Key('today-goal-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 10),
            chips,
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Hedef verileri yüklenemedi.',
                    style: TextStyle(color: t.textMuted, fontSize: 14),
                  ),
                ),
                TextButton(
                  onPressed: () {
                    ref.invalidate(goalSessionsProvider);
                    ref.invalidate(goalProgressProvider(selected));
                  },
                  style: TextButton.styleFrom(
                    minimumSize: const Size(48, 48),
                    foregroundColor: t.text,
                  ),
                  child: const Text('Tekrar dene'),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if ((progressAsync.isLoading && !progressAsync.hasValue) ||
        (namesAsync.isLoading && !namesAsync.hasValue)) {
      return MfCard(
        key: const Key('today-goal-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 10),
            chips,
            const SizedBox(height: 12),
            Semantics(
              label: 'Yükleniyor',
              excludeSemantics: true,
              child: Container(
                height: 120,
                decoration: BoxDecoration(
                  color: t.surfaceMuted,
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
            ),
          ],
        ),
      );
    }

    final progress = progressAsync.value;
    if (progress == null) {
      return MfCard(
        key: const Key('today-goal-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 10),
            chips,
            const SizedBox(height: 12),
            Text('Bu hedef bulunamadı.', style: TextStyle(color: t.textMuted, fontSize: 14)),
          ],
        ),
      );
    }

    final names = namesAsync.value ?? const <String, String>{};
    final tracked = progress.trackedSlug;
    final missingCatalog = tracked != null && !names.containsKey(tracked);
    final moveName = tracked != null
        ? (names[tracked] ?? goalMoveLabels[selected] ?? tracked)
        : (goalMoveLabels[selected] ?? selected);

    if (progress.best == null) {
      return MfCard(
        key: const Key('today-goal-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 10),
            chips,
            const SizedBox(height: 12),
            if (missingCatalog)
              Text(
                '${goalMoveLabels[selected] ?? 'Bu hareket'} henüz katalogda yok.',
                key: const Key('goal-missing-exercise'),
                style: TextStyle(color: t.textMuted, fontSize: 14),
              )
            else ...[
              Text(
                'Henüz $moveName kaydın yok.',
                key: const Key('goal-no-records'),
                style: TextStyle(color: t.textMuted, fontSize: 14),
              ),
              if (progress.nextStep != null) ...[
                const SizedBox(height: 6),
                Text(
                  'İlk basamak: ${progress.nextStep!.label}.',
                  style: TextStyle(color: t.textMuted, fontSize: 14, fontWeight: FontWeight.w500),
                ),
              ],
            ],
          ],
        ),
      );
    }

    final best = progress.best!;
    final bestParts = _splitBestValue(progress.metric, best, unit);
    final bestSemantic = goalValueText(progress.metric, best, unit);
    final changeLine = progress.change8w == null
        ? null
        : _changeText(progress.metric, progress.change8w!, unit);

    final bestDisplay = Semantics(
      label: bestSemantic,
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Text(
            bestParts.number,
            style: TextStyle(
              color: t.text,
              fontFamily: mono ? t.numberFont : t.displayFont,
              fontSize: 44,
              height: 1.0,
              fontWeight: mono ? FontWeight.w900 : FontWeight.w800,
            ),
          ),
          if (bestParts.unitLabel != null) ...[
            const SizedBox(width: 6),
            Text(
              bestParts.unitLabel!,
              style: TextStyle(color: t.textMuted, fontSize: 15, fontWeight: FontWeight.w500),
            ),
          ],
        ],
      ),
    );

    final Widget summaryRow;
    if (changeLine == null) {
      summaryRow = Align(alignment: Alignment.centerLeft, child: bestDisplay);
    } else {
      summaryRow = LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final stackVertically = constraints.maxWidth < 310 && scale > 1.15;
          final changeWidget = Text(
            changeLine,
            textAlign: stackVertically ? TextAlign.start : TextAlign.end,
            style: TextStyle(color: t.textMuted, fontSize: 14, fontWeight: FontWeight.w600),
          );
          if (stackVertically) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [bestDisplay, const SizedBox(height: 6), changeWidget],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              bestDisplay,
              const SizedBox(width: 12),
              Expanded(
                child: Padding(padding: const EdgeInsets.only(bottom: 4), child: changeWidget),
              ),
            ],
          );
        },
      );
    }

    final thisWeek = progress.weekly.isEmpty ? null : progress.weekly.last;
    final thisWeekText = thisWeek == null
        ? 'kayıt yok'
        : goalValueText(progress.metric, thisWeek, unit);
    final chartSemantics = 'Son 8 hafta: en iyi $bestSemantic, bu hafta $thisWeekText';

    return MfCard(
      key: const Key('today-goal-card'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 10),
          chips,
          const SizedBox(height: 12),
          Text(
            '$moveName · ${_metricLabel(progress.metric)}',
            style: TextStyle(color: t.textMuted, fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(height: 8),
          summaryRow,
          const SizedBox(height: 14),
          Semantics(
            label: chartSemantics,
            excludeSemantics: true,
            child: SizedBox(
              key: const Key('goal-bars-chart'),
              height: 120,
              width: double.infinity,
              child: CustomPaint(
                painter: GoalBarsPainter(
                  weekly: progress.weekly,
                  accentColor: t.accent,
                  mutedColor: t.textMuted,
                  textScaler: MediaQuery.textScalerOf(context),
                ),
              ),
            ),
          ),
          if (progress.nextStep != null) ...[
            const SizedBox(height: 12),
            Text(
              'Bir sonraki basamak: ${progress.nextStep!.label}.',
              style: TextStyle(color: t.textMuted, fontSize: 14, fontWeight: FontWeight.w500),
            ),
          ],
        ],
      ),
    );
  }
}

class _GoalChip extends StatelessWidget {
  const _GoalChip({super.key, required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: label,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: Container(
                constraints: const BoxConstraints(minHeight: 36),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                decoration: ShapeDecoration(
                  color: selected ? t.accent : t.surfaceMuted,
                  shape: StadiumBorder(side: BorderSide(color: selected ? t.accent : t.border)),
                ),
                alignment: Alignment.center,
                child: Text(
                  label,
                  style: TextStyle(
                    color: selected ? t.onAccent : t.text,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
