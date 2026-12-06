import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/rank_providers.dart';
import '../../app/today_provider.dart';
import '../../domain/date_labels.dart';
import '../../domain/dates.dart';
import '../../domain/turkish_text.dart';
import '../components/dot_grid.dart';
import '../components/mf_button.dart';
import '../components/mf_card.dart';
import '../theme/mf_theme.dart';
import 'measure_sheet.dart';
import 'rank_history_painter.dart';
import 'tier_badge.dart';

const _sourcePriority = <String, int>{'device': 2, 'manual': 1, 'tape': 0};

BodyMeasurementEntry? _latestMeasurement(List<BodyMeasurementEntry> entries, LocalDate todayDate) {
  BodyMeasurementEntry? best;
  for (final m in entries) {
    if (m.date.compareTo(todayDate) > 0) continue;
    if (best == null ||
        m.date.compareTo(best.date) > 0 ||
        (m.date == best.date &&
            (_sourcePriority[m.source] ?? 0) > (_sourcePriority[best.source] ?? 0))) {
      best = m;
    }
  }
  return best;
}

String _commaDecimal(double value) => value.toStringAsFixed(1).replaceAll('.', ',');

/// Genel rank, bileşenleri, 90 günlük gidişat, 6 bölge, mezura ölçümü ve kademe yol haritası.
class RankScreen extends ConsumerWidget {
  const RankScreen({super.key});

  Future<void> _confirmDeleteMeasurement(
    BuildContext context,
    WidgetRef ref,
    BodyMeasurementEntry entry,
    LocalDate todayDate,
  ) async {
    final prefix = entry.date == todayDate ? 'Bugünkü' : formatDayMonth(entry.date);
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
                  '${formatDayMonth(entry.date)} · yağ %${_commaDecimal(entry.bodyFatPct)}',
                  style: TextStyle(color: t.textMuted, fontSize: 14, fontWeight: FontWeight.w500),
                ),
                const SizedBox(height: 14),
                MfButton(
                  key: const Key('rank-measure-delete-confirm'),
                  label: '$prefix ölçümünü sil',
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

    final repo = ref.read(measurementRepositoryProvider);
    final messenger = ScaffoldMessenger.of(context);
    final bottomGap = MediaQuery.paddingOf(context).bottom + 12;
    try {
      final deleted = await repo.delete(entry.date, source: entry.source);
      if (deleted == null || !context.mounted) return;
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: const Text('Ölçüm silindi'),
            duration: const Duration(seconds: 5),
            persist: false,
            behavior: SnackBarBehavior.floating,
            margin: EdgeInsets.fromLTRB(16, 0, 16, bottomGap),
            action: SnackBarAction(
              label: 'Geri al',
              onPressed: () => unawaited(
                repo
                    .restore(deleted)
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
    final rankAsync = ref.watch(rankResultProvider);
    final measurements =
        ref.watch(bodyMeasurementsProvider).value ?? const <BodyMeasurementEntry>[];
    final todayDate = ref.watch(todayProvider).date;

    return MfBackground(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          backgroundColor: Colors.transparent,
          elevation: 0,
          scrolledUnderElevation: 0,
          foregroundColor: t.text,
          title: Text(
            mono ? turkishUpper('Rank') : 'Rank',
            style: TextStyle(fontFamily: t.displayFont, fontWeight: FontWeight.w700),
          ),
        ),
        body: SafeArea(
          top: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: _buildBody(context, ref, t, rankAsync, measurements, todayDate),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    WidgetRef ref,
    MfTheme t,
    AsyncValue<RankResult> rankAsync,
    List<BodyMeasurementEntry> measurements,
    LocalDate todayDate,
  ) {
    if (rankAsync.hasError && !rankAsync.hasValue) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                  'Rank yüklenemedi.',
                  style: TextStyle(color: t.textMuted, fontSize: 15),
                ),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => ref.invalidate(rankResultProvider),
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 48),
                  foregroundColor: t.text,
                ),
                child: const Text('Tekrar dene'),
              ),
            ],
          ),
        ),
      );
    }

    if (rankAsync.isLoading && !rankAsync.hasValue) {
      return const Center(child: CircularProgressIndicator());
    }

    final result = rankAsync.value!;
    final latestEntry = _latestMeasurement(measurements, todayDate);
    final isEmptyState =
        result.general.score == 0 && result.trainingDays28 == 0 && result.latestBody == null;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _GeneralCard(result: result),
          const SizedBox(height: 14),
          _BreakdownCard(result: result),
          const SizedBox(height: 14),
          _HistoryCard(result: result),
          const SizedBox(height: 14),
          _RegionsCard(result: result),
          const SizedBox(height: 14),
          _MeasurementCard(
            result: result,
            latestEntry: latestEntry,
            isEmptyState: isEmptyState,
            onMeasure: () => unawaited(showMeasureSheet(context)),
            onFirstWorkout: () => GoRouter.maybeOf(context)?.go('/antrenman'),
            onLongPressLatest: latestEntry == null
                ? null
                : () => unawaited(_confirmDeleteMeasurement(context, ref, latestEntry, todayDate)),
          ),
          const SizedBox(height: 14),
          _TierRoadmapCard(currentTier: result.general.tier),
        ],
      ),
    );
  }
}

class _GeneralCard extends StatelessWidget {
  const _GeneralCard({required this.result});

  final RankResult result;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final general = result.general;
    final tierName = rankTierNames[general.tier] ?? '';
    final pct = (general.progressInDivision * 100).round();
    final semLabel = 'Genel rank $tierName ${general.division}, yüzde $pct';
    final isTop = general.score >= 1500 || result.pointsToNextDivision == 0;
    final nextLabel = general.index < 14
        ? TierScore.fromScore((general.index + 1) * 100).label
        : general.label;

    return Semantics(
      label: semLabel,
      excludeSemantics: true,
      child: MfCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                TierBadge(tier: general.tier, size: 40),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    general.label,
                    style: TextStyle(
                      color: t.text,
                      fontFamily: t.displayFont,
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                      height: 1.1,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            _ProgressBar(value: general.progressInDivision, height: 10),
            const SizedBox(height: 10),
            if (isTop)
              Text(
                'En üst basamak',
                style: TextStyle(color: t.textMuted, fontSize: 13, fontWeight: FontWeight.w600),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Bir sonraki: $nextLabel · ${result.pointsToNextDivision} puan',
                    style: TextStyle(color: t.textMuted, fontSize: 13, fontWeight: FontWeight.w500),
                  ),
                  if (result.daysToNextDivision != null)
                    Text(
                      '≈ ${result.daysToNextDivision} gün',
                      style: TextStyle(color: t.accent, fontSize: 13, fontWeight: FontWeight.w700),
                    ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _BreakdownCard extends StatelessWidget {
  const _BreakdownCard({required this.result});

  final RankResult result;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final bodyFacts = result.latestBody;
    final bodyText = result.body != null && bodyFacts != null
        ? 'Vücut · yağ %${_commaDecimal(bodyFacts.bodyFatPct)} · FFMI ${_commaDecimal(bodyFacts.ffmi)}'
        : "Ölçüm yok · rankın Gümüş I'de sınırlı";

    return MfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Neden bu rank',
              style: TextStyle(
                color: t.text,
                fontFamily: t.displayFont,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          _BreakdownRow(label: bodyText, value: result.body ?? 0),
          const SizedBox(height: 12),
          _BreakdownRow(
            label: 'Antrenman · 28 günde ${result.trainingDays28} gün',
            value: result.training,
          ),
          const SizedBox(height: 12),
          _BreakdownRow(
            label:
                'Diyet · 28 günde ${result.dietLoggedDays28} gün kayıt, '
                '${result.dietOnTargetDays28} gün hedefte',
            value: result.diet,
          ),
        ],
      ),
    );
  }
}

class _BreakdownRow extends StatelessWidget {
  const _BreakdownRow({required this.label, required this.value});

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: TextStyle(color: t.text, fontSize: 13, fontWeight: FontWeight.w500),
        ),
        const SizedBox(height: 6),
        _ProgressBar(value: value, height: 6),
      ],
    );
  }
}

class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.result});

  final RankResult result;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return MfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Son 90 gün',
              style: TextStyle(
                color: t.text,
                fontFamily: t.displayFont,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Semantics(
            label: 'Son 90 günlük genel rank grafiği',
            excludeSemantics: true,
            child: SizedBox(
              height: 140,
              width: double.infinity,
              child: CustomPaint(
                painter: RankHistoryPainter(
                  points: result.history,
                  accentColor: t.accent,
                  surfaceColor: t.surface,
                  mutedColor: t.textMuted,
                  borderColor: t.border,
                  textScaler: MediaQuery.textScalerOf(context),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RegionsCard extends StatelessWidget {
  const _RegionsCard({required this.result});

  final RankResult result;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return MfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Bölgeler',
              style: TextStyle(
                color: t.text,
                fontFamily: t.displayFont,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (var i = 0; i < RankRegion.values.length; i++) ...[
            if (i > 0) Divider(height: 1, color: t.border),
            _RegionRow(
              region: RankRegion.values[i],
              rank:
                  result.regions[RankRegion.values[i]] ??
                  RegionRank(score: TierScore.fromScore(0), change7d: 0),
            ),
          ],
        ],
      ),
    );
  }
}

class _RegionRow extends StatelessWidget {
  const _RegionRow({required this.region, required this.rank});

  final RankRegion region;
  final RegionRank rank;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final changeText = rank.change7d > 0
        ? '▲ ${rank.change7d}'
        : (rank.change7d < 0 ? '▼ ${rank.change7d.abs()}' : '—');
    final changeColor = rank.change7d > 0 ? t.accent : (rank.change7d < 0 ? t.danger : t.textMuted);
    final daysSince = rank.daysSinceTrained;
    final showStale = daysSince != null && daysSince >= 7;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          TierBadge(tier: rank.score.tier, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              spacing: 8,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  rankRegionNames[region]!,
                  style: TextStyle(color: t.text, fontSize: 14, fontWeight: FontWeight.w600),
                ),
                if (showStale)
                  Text(
                    '$daysSince gün',
                    style: TextStyle(color: t.warning, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            rank.score.label,
            style: TextStyle(color: t.textMuted, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44),
            child: Text(
              changeText,
              textAlign: TextAlign.end,
              style: TextStyle(color: changeColor, fontSize: 13, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _MeasurementCard extends StatelessWidget {
  const _MeasurementCard({
    required this.result,
    required this.latestEntry,
    required this.isEmptyState,
    required this.onMeasure,
    required this.onFirstWorkout,
    required this.onLongPressLatest,
  });

  final RankResult result;
  final BodyMeasurementEntry? latestEntry;
  final bool isEmptyState;
  final VoidCallback onMeasure;
  final VoidCallback onFirstWorkout;
  final VoidCallback? onLongPressLatest;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final body = result.latestBody;
    final LocalDate? latestDate =
        latestEntry?.date ??
        (body == null ? null : formatLocalDate(body.day.year, body.day.month, body.day.day));
    final double? fatPct = latestEntry?.bodyFatPct ?? body?.bodyFatPct;

    Widget summaryWidget;
    if (latestDate != null && fatPct != null) {
      final info = Wrap(
        spacing: 8,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(
            'Son ölçüm: ${formatDayMonth(latestDate)} · yağ %${_commaDecimal(fatPct)}',
            style: TextStyle(color: t.text, fontSize: 14, fontWeight: FontWeight.w500),
          ),
          if (result.measurementStale)
            Text(
              'Ölçüm eski',
              style: TextStyle(color: t.warning, fontSize: 13, fontWeight: FontWeight.w700),
            ),
        ],
      );

      summaryWidget = Semantics(
        onLongPressHint: onLongPressLatest == null ? null : 'Ölçümü sil',
        onLongPress: onLongPressLatest,
        child: Material(
          type: MaterialType.transparency,
          borderRadius: BorderRadius.circular(10),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: const Key('rank-latest-measurement'),
            onLongPress: onLongPressLatest,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Padding(padding: const EdgeInsets.symmetric(vertical: 6), child: info),
              ),
            ),
          ),
        ),
      );
    } else {
      summaryWidget = Text('Henüz ölçüm yok', style: TextStyle(color: t.textMuted, fontSize: 14));
    }

    return MfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Vücut ölçümü',
              style: TextStyle(
                color: t.text,
                fontFamily: t.displayFont,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 8),
          summaryWidget,
          const SizedBox(height: 12),
          MfButton(key: const Key('rank-measure-button'), label: 'Ölç', onPressed: onMeasure),
          if (isEmptyState) ...[
            const SizedBox(height: 8),
            MfButton(
              key: const Key('rank-first-workout-button'),
              label: 'İlk antrenmanını kaydet',
              secondary: true,
              onPressed: onFirstWorkout,
            ),
          ],
        ],
      ),
    );
  }
}

class _TierRoadmapCard extends StatelessWidget {
  const _TierRoadmapCard({required this.currentTier});

  final RankTier currentTier;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return MfCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
              'Kademe yol haritası',
              style: TextStyle(
                color: t.text,
                fontFamily: t.displayFont,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            children: [
              for (final tier in RankTier.values)
                Semantics(
                  selected: tier == currentTier,
                  label:
                      '${rankTierNames[tier]}${tier == currentTier ? ', bulunduğun kademe' : ''}',
                  excludeSemantics: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: tier == currentTier ? t.surfaceMuted : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: tier == currentTier ? t.accent : t.border,
                        width: tier == currentTier ? 1.5 : 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TierBadge(tier: tier, size: 28),
                        const SizedBox(height: 4),
                        Text(
                          rankTierNames[tier]!,
                          style: TextStyle(
                            color: tier == currentTier ? t.text : t.textMuted,
                            fontSize: 12,
                            fontWeight: tier == currentTier ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar({required this.value, required this.height});

  final double value;
  final double height;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final clamped = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: height,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: t.surfaceMuted),
            FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: clamped,
              child: ColoredBox(color: t.accent),
            ),
          ],
        ),
      ),
    );
  }
}
