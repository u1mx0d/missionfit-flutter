import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/profile_controller.dart';
import '../../app/today_provider.dart';
import '../../app/weight_providers.dart';
import '../../domain/date_labels.dart';
import '../../domain/format.dart';
import '../../domain/turkish_text.dart';
import '../../domain/units.dart';
import '../../domain/week.dart';
import '../../domain/weight_trend.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';
import 'weigh_in_sheet.dart';
import 'weight_chart_painter.dart';

/// Bugün ekranı Gidişat bölümü Kilo kartı: son kilo, 30 günlük değişim, 12 haftalık
/// ortalama eğrisi (≥4 hafta), Tartıl düğmesi ve uzun basınca kayıt silme.
class TodayWeightCard extends ConsumerWidget {
  const TodayWeightCard({super.key});

  Future<void> _confirmDeleteLatest(
    BuildContext context,
    WidgetRef ref,
    WeightEntry latest,
    LocalDate todayDate,
    WeightUnit unit,
  ) async {
    final prefix = latest.date == todayDate ? 'Bugünkü' : formatDayMonth(latest.date);
    final deleteLabel = '$prefix kaydını sil';
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: mf(context).surface,
      builder: (ctx) {
        final t = mf(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '${formatDayMonth(latest.date)} · ${formatWeight(latest.kg, unit)}',
                  style: TextStyle(color: t.textMuted, fontSize: 14, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 14),
                MfButton(
                  key: const Key('weigh-in-delete-confirm'),
                  label: deleteLabel,
                  danger: true,
                  onPressed: () => Navigator.of(ctx).pop(true),
                ),
                const SizedBox(height: 8),
                MfButton(
                  label: 'Vazgeç',
                  secondary: true,
                  onPressed: () => Navigator.of(ctx).pop(false),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (confirmed != true || !context.mounted) return;

    final repo = ref.read(weightRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final bottomGap = MediaQuery.paddingOf(context).bottom + 12;
    try {
      final deleted = await repo.delete(latest.date);
      if (deleted == null || !context.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Tartı silindi'),
            duration: const Duration(seconds: 5),
            persist: false,
            behavior: SnackBarBehavior.floating,
            margin: EdgeInsets.fromLTRB(16, 0, 16, bottomGap),
            action: SnackBarAction(
              label: 'Geri al',
              onPressed: () => unawaited(
                repo
                    .log(deleted.date, deleted.kg)
                    .then(
                      (_) {},
                      onError: (Object _) {
                        if (!context.mounted) return;
                        messenger.showSnackBar(
                          const SnackBar(content: Text('İşlem yapılamadı. Tekrar dene.')),
                        );
                      },
                    ),
              ),
            ),
          ),
        );
    } catch (_) {
      if (!context.mounted) return;
      messenger.showSnackBar(const SnackBar(content: Text('İşlem yapılamadı. Tekrar dene.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final today = ref.watch(todayProvider);
    final profile = ref.watch(profileProvider).value;
    final unit = profile?.units ?? WeightUnit.kg;
    final weekStartsOn = profile?.weekStartsOn ?? WeekStartsOn.monday;
    final entriesAsync = ref.watch(weightEntriesProvider);

    final header = Row(
      children: [
        Expanded(
          child: Text(
            mono ? turkishUpper('Kilo') : 'Kilo',
            style: TextStyle(
              color: t.textMuted,
              fontSize: mono ? 12 : 13,
              fontWeight: FontWeight.w600,
              letterSpacing: mono ? 1.6 : 0.2,
            ),
          ),
        ),
        _WeighInPillButton(onTap: () => unawaited(showWeighInSheet(context))),
      ],
    );

    if (entriesAsync.isLoading && !entriesAsync.hasValue) {
      return MfCard(
        key: const Key('today-weight-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 12),
            Semantics(
              label: 'Yükleniyor',
              excludeSemantics: true,
              child: Container(
                height: 92,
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

    if (entriesAsync.hasError && !entriesAsync.hasValue) {
      return MfCard(
        key: const Key('today-weight-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 8),
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Semantics(
                  liveRegion: true,
                  child: Text(
                    'Tartı verileri yüklenemedi.',
                    style: TextStyle(color: t.textMuted, fontSize: 14),
                  ),
                ),
                TextButton(
                  onPressed: () => ref.invalidate(weightEntriesProvider),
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

    final entries = entriesAsync.value ?? const <WeightEntry>[];
    final sorted = entries.toList()..sort((a, b) => a.date.compareTo(b.date));
    final past = sorted.where((e) => e.date.compareTo(today.date) <= 0).toList();

    if (sorted.isEmpty) {
      return MfCard(
        key: const Key('today-weight-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            const SizedBox(height: 12),
            Text(
              'Haftada bir tartıl, gidişatını burada gör.',
              style: TextStyle(color: t.textMuted, fontSize: 14),
            ),
          ],
        ),
      );
    }

    final latest = sorted.last;
    final latestText = formatAmount(fromKg(latest.kg, unit));
    final changeKg = changeOverDays(past, today.date, days: 30);
    String? trendLine;
    if (changeKg != null) {
      final absVal = fromKg(changeKg.abs(), unit);
      final sign = absVal == 0 ? '' : (changeKg < 0 ? '\u2212' : '+');
      final changePart = '30 günde $sign${formatAmount(absVal)} ${unit.name}';
      final dir = trendDirection(changeKg, profile?.goal);
      trendLine = dir == null ? changePart : '$changePart · ${trendText(dir)}';
    }

    final weeks = weeklyAverages(past, today.date, weekStartsOn, weeks: 12);
    final hasChart = weeks.length >= 4;

    void onLongPressLatest() =>
        unawaited(_confirmDeleteLatest(context, ref, latest, today.date, unit));

    final weightDisplay = Semantics(
      label: '$latestText ${unit.name}',
      onLongPressHint: 'Kaydı sil',
      onLongPress: onLongPressLatest,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(10),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: const Key('today-weight-latest'),
          onLongPress: onLongPressLatest,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    latestText,
                    style: TextStyle(
                      color: t.text,
                      fontFamily: mono ? t.numberFont : t.displayFont,
                      fontSize: 48,
                      height: 1.0,
                      fontWeight: mono ? FontWeight.w900 : FontWeight.w800,
                    ),
                  ),
                  const SizedBox(width: 6),
                  Text(
                    unit.name,
                    style: TextStyle(color: t.textMuted, fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    final Widget summaryRow;
    if (trendLine == null) {
      summaryRow = Align(alignment: Alignment.centerLeft, child: weightDisplay);
    } else {
      final line = trendLine;
      summaryRow = LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final stackVertically = constraints.maxWidth < 310 && scale > 1.15;
          final trendWidget = Text(
            line,
            textAlign: stackVertically ? TextAlign.start : TextAlign.end,
            style: TextStyle(color: t.textMuted, fontSize: 14, fontWeight: FontWeight.w600),
          );
          if (stackVertically) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [weightDisplay, const SizedBox(height: 6), trendWidget],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              weightDisplay,
              const SizedBox(width: 12),
              Expanded(
                child: Padding(padding: const EdgeInsets.only(bottom: 4), child: trendWidget),
              ),
            ],
          );
        },
      );
    }

    return MfCard(
      key: const Key('today-weight-card'),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 8),
          summaryRow,
          const SizedBox(height: 14),
          if (hasChart)
            Semantics(
              label:
                  '12 haftada ${formatAmount(fromKg(weeks.first.avgKg, unit))} ${unit.name}\'dan '
                  '${formatAmount(fromKg(weeks.last.avgKg, unit))} ${unit.name}\'a',
              excludeSemantics: true,
              child: SizedBox(
                key: const Key('weight-chart'),
                height: 140,
                width: double.infinity,
                child: CustomPaint(
                  painter: WeightChartPainter(
                    points: weeks,
                    accentColor: t.accent,
                    surfaceColor: t.surface,
                    mutedColor: t.textMuted,
                    textScaler: MediaQuery.textScalerOf(context),
                  ),
                ),
              ),
            )
          else
            Text(
              'Grafik için en az 4 hafta tartı gerekiyor.',
              style: TextStyle(color: t.textMuted, fontSize: 14),
            ),
        ],
      ),
    );
  }
}

class _WeighInPillButton extends StatelessWidget {
  const _WeighInPillButton({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      button: true,
      label: 'Tartıl',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: const Key('today-weigh-in-button'),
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
                  color: t.surfaceMuted,
                  shape: StadiumBorder(side: BorderSide(color: t.border)),
                ),
                alignment: Alignment.center,
                child: Text(
                  'Tartıl',
                  style: TextStyle(color: t.text, fontSize: 14, fontWeight: FontWeight.w600),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
