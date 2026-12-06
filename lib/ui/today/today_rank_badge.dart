import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/rank_providers.dart';
import '../components/dot_grid.dart';
import '../rank/tier_badge.dart';

/// Bugün ekranı selam satırının sağındaki genel rank rozeti; dokununca `/rank` ekranını açar.
class TodayRankBadge extends ConsumerWidget {
  const TodayRankBadge({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rankAsync = ref.watch(rankResultProvider);
    final t = mf(context);

    // Hata önce: Riverpod yeniden denerken durum hem hata hem yükleniyor olabilir.
    if (rankAsync.hasError && !rankAsync.hasValue) {
      return const SizedBox.shrink();
    }

    if (rankAsync.isLoading && !rankAsync.hasValue) {
      return Semantics(
        label: 'Rank yükleniyor',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          child: Center(
            widthFactor: 1,
            child: Container(
              width: 92,
              height: 32,
              decoration: BoxDecoration(
                color: t.surfaceMuted,
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
        ),
      );
    }

    final result = rankAsync.value;
    if (result == null) return const SizedBox.shrink();

    final general = result.general;
    final tierName = rankTierNames[general.tier] ?? '';
    final semLabel = 'Genel rank $tierName ${general.division}, Rank ekranını aç';

    return Semantics(
      button: true,
      label: semLabel,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => GoRouter.maybeOf(context)?.push('/rank'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            child: Center(
              widthFactor: 1,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: t.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TierBadge(tier: general.tier, size: 18),
                    const SizedBox(width: 6),
                    Text(
                      general.label,
                      style: TextStyle(
                        color: t.text,
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        height: 1.2,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
