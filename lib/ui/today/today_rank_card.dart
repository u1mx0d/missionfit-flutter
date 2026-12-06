import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/profile_controller.dart';
import '../../app/rank_providers.dart';
import '../../domain/turkish_text.dart';
import '../components/dot_grid.dart';
import '../components/mf_card.dart';
import '../rank/tier_badge.dart';
import '../theme/mf_theme.dart';

/// Bugün ekranı Gidişat bölümü Rank kartı: genel basamak, basamak içi ilerleme çubuğu,
/// en zayıf bölge özeti ve basamak yükselince tek seferlik kutlama bandı.
class TodayRankCard extends ConsumerStatefulWidget {
  const TodayRankCard({super.key});

  /// Kullanıcının son gördüğü genel rank basamağı indeksi (0..14) için tercih anahtarı.
  static String lastSeenKey(String userId) => 'rank.lastSeenDivision.$userId';

  @override
  ConsumerState<TodayRankCard> createState() => _TodayRankCardState();
}

class _TodayRankCardState extends ConsumerState<TodayRankCard> {
  String? _celebratingLabel;
  Timer? _dismissTimer;
  String? _lastUserId;
  int? _lastHandledIndex;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final current = ref.read(rankResultProvider).value;
      if (current != null) _handleResult(current);
    });
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    super.dispose();
  }

  void _dismissBanner() {
    _dismissTimer?.cancel();
    _dismissTimer = null;
    if (mounted && _celebratingLabel != null) {
      setState(() => _celebratingLabel = null);
    }
  }

  void _handleResult(RankResult result) {
    final userId = ref.read(signedInUserIdProvider);
    if (userId == null) return;
    // Veri henüz inmediyse (yeni cihaz) geçici düşük puan kaydedilmez ve kutlanmaz.
    if (!ref.read(rankDataReadyProvider)) return;
    final currentIndex = result.general.index;
    if (_lastUserId == userId && _lastHandledIndex == currentIndex) return;
    _lastUserId = userId;
    _lastHandledIndex = currentIndex;

    final prefs = ref.read(sharedPreferencesProvider);
    final key = TodayRankCard.lastSeenKey(userId);
    final saved = prefs.getInt(key);

    if (saved == null) {
      unawaited(prefs.setInt(key, currentIndex));
      return;
    }

    if (currentIndex > saved) {
      _dismissTimer?.cancel();
      _dismissTimer = Timer(const Duration(seconds: 4), _dismissBanner);
      unawaited(HapticFeedback.heavyImpact());
      unawaited(prefs.setInt(key, currentIndex));
      if (mounted) {
        setState(() => _celebratingLabel = result.general.label);
      }
      return;
    }

    if (currentIndex < saved) {
      unawaited(prefs.setInt(key, currentIndex));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<RankResult>>(rankResultProvider, (_, next) {
      final result = next.value;
      if (result != null) _handleResult(result);
    });
    ref.listen<bool>(rankDataReadyProvider, (_, ready) {
      final result = ref.read(rankResultProvider).value;
      if (ready && result != null) _handleResult(result);
    });
    ref.listen<String?>(signedInUserIdProvider, (_, _) {
      final result = ref.read(rankResultProvider).value;
      if (result != null) _handleResult(result);
    });

    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final rankAsync = ref.watch(rankResultProvider);

    if (rankAsync.hasError && !rankAsync.hasValue) {
      return const SizedBox.shrink();
    }

    final headerText = Text(
      mono ? turkishUpper('Rank') : 'Rank',
      style: TextStyle(
        color: t.textMuted,
        fontSize: mono ? 12 : 13,
        fontWeight: FontWeight.w600,
        letterSpacing: mono ? 1.6 : 0.2,
      ),
    );

    if (rankAsync.isLoading && !rankAsync.hasValue) {
      return MfCard(
        key: const Key('today-rank-card'),
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            headerText,
            const SizedBox(height: 12),
            Semantics(
              label: 'Rank yükleniyor',
              excludeSemantics: true,
              child: Container(
                height: 64,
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

    final result = rankAsync.value;
    if (result == null) return const SizedBox.shrink();

    final general = result.general;
    final weakestName = rankRegionNames[result.weakestRegion] ?? '';
    final weakestScore = result.regions[result.weakestRegion]?.score;
    final weakestLine = weakestScore == null
        ? 'En zayıf: $weakestName'
        : 'En zayıf: $weakestName · ${weakestScore.label}';

    final tierName = rankTierNames[general.tier] ?? '';
    final pct = (general.progressInDivision * 100).round();
    final semLabel =
        'Genel rank $tierName ${general.division}, yüzde $pct, $weakestLine, Rank ekranını aç';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_celebratingLabel != null) ...[
          Center(
            child: _DivisionBanner(
              key: const Key('today-rank-celebration'),
              label: _celebratingLabel!,
              onDismiss: _dismissBanner,
            ),
          ),
          const SizedBox(height: 8),
        ],
        MfCard(
          key: const Key('today-rank-card'),
          padding: EdgeInsets.zero,
          child: Semantics(
            button: true,
            label: semLabel,
            excludeSemantics: true,
            child: Material(
              type: MaterialType.transparency,
              borderRadius: BorderRadius.circular(t.radius),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => GoRouter.maybeOf(context)?.push('/rank'),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        headerText,
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            TierBadge(tier: general.tier, size: 32),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                general.label,
                                style: TextStyle(
                                  color: t.text,
                                  fontFamily: t.displayFont,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                  height: 1.15,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _DivisionBar(value: general.progressInDivision),
                        const SizedBox(height: 10),
                        Text(
                          weakestLine,
                          style: TextStyle(
                            color: t.textMuted,
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DivisionBar extends StatelessWidget {
  const _DivisionBar({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final clamped = value.clamp(0.0, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: SizedBox(
        height: 8,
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

/// Kart üstündeki tek satırlık basamak atlama kutlaması (`_RecordBanner` diliyle uyumlu).
class _DivisionBanner extends StatefulWidget {
  const _DivisionBanner({required this.label, required this.onDismiss, super.key});

  final String label;
  final VoidCallback onDismiss;

  @override
  State<_DivisionBanner> createState() => _DivisionBannerState();
}

class _DivisionBannerState extends State<_DivisionBanner> with SingleTickerProviderStateMixin {
  static final _blink = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.3), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 0.3, end: 1.0), weight: 1),
  ]);

  static final _glow = TweenSequence<double>([
    TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0), weight: 1),
    TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0), weight: 2),
  ]);

  late final AnimationController _ctrl;
  bool? _reduced;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 600));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced == _reduced) return;
    _reduced = reduced;
    if (reduced) {
      _ctrl.stop();
      _ctrl.value = 1.0;
    } else {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void didUpdateWidget(_DivisionBanner old) {
    super.didUpdateWidget(old);
    if (old.label != widget.label && !(_reduced ?? false)) {
      _ctrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final text = 'Yeni basamak: ${widget.label}';

    final pill = AnimatedBuilder(
      animation: _ctrl,
      builder: (context, child) {
        if (mono) {
          return Opacity(opacity: _blink.evaluate(_ctrl), child: child);
        }
        final g = _glow.evaluate(_ctrl);
        return DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            color: t.accent.withValues(alpha: 0.14 + 0.22 * g),
            boxShadow: g > 0
                ? <BoxShadow>[
                    BoxShadow(
                      color: t.accent.withValues(alpha: 0.4 * g),
                      blurRadius: 16 * g,
                      spreadRadius: 1 * g,
                    ),
                  ]
                : null,
          ),
          child: child,
        );
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: mono
            ? BoxDecoration(
                borderRadius: BorderRadius.circular(999),
                color: t.surface,
                border: Border.all(color: t.accent),
              )
            : null,
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: mono ? t.displayFont : t.bodyFont,
            color: t.text,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            letterSpacing: mono ? 0.6 : 0.2,
          ),
        ),
      ),
    );

    return Semantics(
      button: true,
      liveRegion: true,
      label: '$text, kapatmak için dokun',
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: widget.onDismiss,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(widthFactor: 1, child: pill),
          ),
        ),
      ),
    );
  }
}
