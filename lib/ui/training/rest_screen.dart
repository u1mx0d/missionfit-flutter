import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show Ticker;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/active_workout_controller.dart';
import '../../app/profile_controller.dart';
import '../../app/rest_timer.dart';
import '../../app/today_provider.dart' show clockProvider;
import '../../app/workout_providers.dart';
import '../../domain/format.dart';
import '../../domain/records.dart';
import '../../domain/turkish_text.dart';
import '../../domain/units.dart';
import '../../domain/weight_step.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

/// Dinlenme ekranı: odak modunun üstünde tam ekran açılır. Büyük geri sayım
/// (Mono: 60 noktalı halka, Canlı: yeşil halka), ±15 sn, sıradaki set, Atla.
class RestScreen extends ConsumerWidget {
  const RestScreen({required this.onEditLast, super.key});

  /// "Son seti düzenle": sayaç durur, odak modu son seti açar.
  final VoidCallback onEditLast;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final rest = ref.watch(restTimerProvider);
    if (rest == null) return const SizedBox.shrink();
    final w = ref.watch(activeWorkoutControllerProvider).value;
    final banner = ref.watch(recordBannerProvider);
    final timer = ref.read(restTimerProvider.notifier);
    String up(String s) => mono ? turkishUpper(s) : s;

    final plan = w?.plan.where((p) => p.exerciseId == rest.exerciseId).firstOrNull;
    final done = w?.doneSets(rest.exerciseId) ?? 0;
    final target = math.max(plan?.targetSets ?? done, done);
    final doneCaption = 'Set $done/$target bitti';

    final content = SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          mono ? 'DİNLENME' : 'Dinlen',
                          style: TextStyle(
                            color: mono ? t.textMuted : t.text,
                            fontSize: mono ? 12 : 16,
                            fontWeight: mono ? FontWeight.w500 : FontWeight.w700,
                            letterSpacing: mono ? 1.7 : 0,
                          ),
                        ),
                      ),
                      Text(
                        up(doneCaption),
                        style: TextStyle(
                          color: t.textMuted,
                          fontSize: 12,
                          letterSpacing: mono ? 1.2 : 0,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (banner != null && banner.exerciseId == rest.exerciseId) ...[
                          const SizedBox(height: 8),
                          Center(
                            child: _RecordBanner(key: const Key('rest-record'), record: banner),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Center(child: _RestClock(rest: rest)),
                        const SizedBox(height: 12),
                        Wrap(
                          alignment: WrapAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            _AdjustButton(
                              label: up('–15 sn'),
                              semanticLabel: 'Dinlenmeyi 15 saniye kısalt',
                              onPressed: () => unawaited(timer.adjust(-15)),
                            ),
                            _AdjustButton(
                              label: up('+15 sn'),
                              semanticLabel: 'Dinlenmeyi 15 saniye uzat',
                              onPressed: () => unawaited(timer.adjust(15)),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        const _NextCard(),
                        _MotivationLine(
                          key: const Key('rest-motivation'),
                          exerciseId: rest.exerciseId,
                        ),
                        Center(
                          child: TextButton.icon(
                            onPressed: onEditLast,
                            style: TextButton.styleFrom(
                              foregroundColor: t.text,
                              minimumSize: const Size(48, 48),
                              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 18),
                            label: Text(
                              'Son seti düzenle',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: t.bodyFont,
                                fontWeight: FontWeight.w600,
                                decoration: TextDecoration.underline,
                                decorationColor: t.textMuted,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                      ],
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: () => unawaited(timer.skip()),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(60),
                    shape: const StadiumBorder(),
                    // Ters renk: odak modunun vurgulu "Seti tamamla"sından ayrışır.
                    backgroundColor: t.text,
                    foregroundColor: t.background,
                    textStyle: TextStyle(
                      fontFamily: t.bodyFont,
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: mono ? 1.2 : 0,
                    ),
                  ),
                  child: Text(up('Atla'), semanticsLabel: 'Dinlenmeyi atla'),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    return Material(
      color: t.background,
      child: mono || t.gradientTop == null
          ? MfBackground(child: content)
          : DecoratedBox(
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.45),
                  radius: 0.95,
                  colors: [t.gradientTop!, t.background],
                ),
              ),
              child: content,
            ),
    );
  }
}

/// "kalan 1 dakika 12 saniye" (ekran okuyucu).
String restSemantics(int seconds) {
  final m = seconds ~/ 60, s = seconds % 60;
  final parts = [if (m > 0) '$m dakika', if (s > 0 || m == 0) '$s saniye'];
  return 'kalan ${parts.join(' ')}';
}

/// Halka + kalan süre. Normalde halka her karede akar; "Hareketi azalt" açıkken
/// saniyede bir adım atar ve sürekli kare istenmez. Süre dolunca dinlenme kapanır.
class _RestClock extends ConsumerStatefulWidget {
  const _RestClock({required this.rest});
  final RestState rest;

  @override
  ConsumerState<_RestClock> createState() => _RestClockState();
}

class _RestClockState extends ConsumerState<_RestClock> with SingleTickerProviderStateMixin {
  Ticker? _ticker;
  Timer? _timer;
  bool? _reduced;

  /// Süre dolunca `finishIfDue` bir kez istenir (her karede kuyruğa girmesin).
  bool _finishing = false;

  @override
  void didUpdateWidget(_RestClock old) {
    super.didUpdateWidget(old);
    if (old.rest != widget.rest) _finishing = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced == _reduced) return;
    _reduced = reduced;
    _ticker?.dispose();
    _ticker = null;
    _timer?.cancel();
    _timer = null;
    if (reduced) {
      _timer = Timer.periodic(const Duration(seconds: 1), (_) => _tick());
    } else {
      _ticker = createTicker((_) => _tick())..start();
    }
  }

  @override
  void dispose() {
    _ticker?.dispose();
    _timer?.cancel();
    super.dispose();
  }

  void _tick() {
    if (!mounted) return;
    if (!_finishing && widget.rest.remaining(ref.read(clockProvider)()) == Duration.zero) {
      _finishing = true;
      unawaited(ref.read(restTimerProvider.notifier).finishIfDue());
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final rest = widget.rest;
    final left = rest.remaining(ref.read(clockProvider)());
    final secs = (left.inMilliseconds + 999) ~/ 1000;
    final total = rest.totalSeconds;
    final progress = (_reduced ?? false) ? secs / total : left.inMilliseconds / (total * 1000);
    final size = math.min(210.0, MediaQuery.sizeOf(context).width - 32);

    return Semantics(
      label: restSemantics(secs),
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            RestRing(progress: progress.clamp(0.0, 1.0), mono: mono),
            Padding(
              padding: EdgeInsets.all(size * 0.16),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      formatSeconds(secs),
                      style: TextStyle(
                        fontFamily: t.numberFont,
                        color: t.text,
                        fontSize: 56,
                        height: 1,
                        fontWeight: FontWeight.w900,
                        letterSpacing: mono ? 0 : -1.5,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'KALAN · ${formatSeconds(total)}',
                      style: TextStyle(color: t.textMuted, fontSize: 11, letterSpacing: 1.8),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Geri sayım halkası; [progress] kalan oran (1 = dolu, 0 = bitti).
class RestRing extends StatelessWidget {
  const RestRing({required this.progress, required this.mono, super.key});
  final double progress;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return CustomPaint(
      painter: _RingPainter(
        progress: progress,
        mono: mono,
        on: t.accent,
        off: mono ? Color.lerp(t.border, t.textMuted, 0.35)! : t.text.withValues(alpha: 0.12),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.progress,
    required this.mono,
    required this.on,
    required this.off,
  });
  final double progress;
  final bool mono;
  final Color on;
  final Color off;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.shortestSide / 210;
    final c = size.center(Offset.zero);
    final r = 92 * k;
    if (mono) {
      // 60 nokta: kalan süre kadarı vurgu renginde ve büyük; sınırdaki nokta kısmen.
      final lit = progress * 60;
      final paint = Paint();
      for (var i = 0; i < 60; i++) {
        final f = (lit - i).clamp(0.0, 1.0);
        final a = -math.pi / 2 + i * 2 * math.pi / 60;
        paint.color = Color.lerp(off, on, f)!;
        canvas.drawCircle(
          c + Offset(math.cos(a), math.sin(a)) * r,
          (2.4 + (4.2 - 2.4) * f) * k,
          paint,
        );
      }
      return;
    }
    final stroke = 12 * k;
    final rect = Rect.fromCircle(center: c, radius: r);
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = off,
    );
    if (progress <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * progress,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..color = on,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.progress != progress || old.mono != mono || old.on != on || old.off != off;
}

class _AdjustButton extends StatelessWidget {
  const _AdjustButton({required this.label, required this.semanticLabel, required this.onPressed});
  final String label;
  final String semanticLabel;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(104, 56),
        shape: const StadiumBorder(),
        foregroundColor: t.text,
        backgroundColor: mono ? t.surface : t.text.withValues(alpha: 0.08),
        side: mono ? BorderSide(color: t.border) : BorderSide.none,
        textStyle: TextStyle(
          fontFamily: t.bodyFont,
          fontSize: 15,
          fontWeight: FontWeight.w700,
          letterSpacing: mono ? 1 : 0,
        ),
      ),
      child: Text(label, semanticsLabel: semanticLabel),
    );
  }
}

/// "Sıradaki · Set 3/4 — Bench Press · 62,5 × 8".
class _NextCard extends ConsumerWidget {
  const _NextCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final next = ref.watch(restNextProvider);
    final n = next.value;
    final caption = n == null ? 'Sıradaki' : 'Sıradaki · Set ${n.setNumber}/${n.targetSets}';
    final title = n != null
        ? n.label
        : next.isLoading
        ? '…'
        : 'Hedeflenen setler tamam';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        color: mono ? t.surface : t.text.withValues(alpha: 0.06),
        border: mono ? Border.all(color: t.border) : null,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            mono ? turkishUpper(caption) : caption,
            style: TextStyle(color: t.textMuted, fontSize: 12, letterSpacing: mono ? 1.2 : 0),
          ),
          const SizedBox(height: 4),
          Text(
            title,
            style: TextStyle(color: t.text, fontSize: 16, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

/// Dinlenme saatinin üstündeki tek satırlık kişisel rekor rozeti.
class _RecordBanner extends ConsumerStatefulWidget {
  const _RecordBanner({required this.record, super.key});

  final RecordBreak record;

  @override
  ConsumerState<_RecordBanner> createState() => _RecordBannerState();
}

class _RecordBannerState extends ConsumerState<_RecordBanner> with SingleTickerProviderStateMixin {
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
  void didUpdateWidget(_RecordBanner old) {
    super.didUpdateWidget(old);
    if (old.record != widget.record && !(_reduced ?? false)) {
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
    final r = widget.record;
    final info = ref.watch(exerciseInfoProvider(r.exerciseId)).value;
    final w = ref.watch(activeWorkoutControllerProvider).value;
    final unit = ref.watch(profileProvider.select((p) => p.value?.units)) ?? WeightUnit.kg;
    final equipment =
        info?.equipment ??
        w?.plan.where((p) => p.exerciseId == r.exerciseId).firstOrNull?.equipment ??
        'barbell';
    final valueText = switch (r.metric) {
      RecordMetric.reps => '${r.value.round()} tekrar',
      RecordMetric.duration => formatSeconds(r.value.round()),
      RecordMetric.weight => '${formatAmount(shownWeight(r.value, equipment, unit))} ${unit.name}',
    };
    final label = 'YENİ REKOR · ${info?.nameTr ?? '…'} $valueText';

    return AnimatedBuilder(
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
                ? [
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
          label,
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
  }
}

/// Dinlenme ekranında egzersiz için tek olumlu motivasyon satırı (dinlenme boyunca sabit).
class _MotivationLine extends ConsumerStatefulWidget {
  const _MotivationLine({required this.exerciseId, super.key});

  final String exerciseId;

  @override
  ConsumerState<_MotivationLine> createState() => _MotivationLineState();
}

class _MotivationLineState extends ConsumerState<_MotivationLine> {
  String? _line;
  int _loadId = 0;
  ProviderSubscription<AsyncValue<String?>>? _sub;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_MotivationLine old) {
    super.didUpdateWidget(old);
    if (old.exerciseId != widget.exerciseId) {
      _line = null;
      _load();
    }
  }

  @override
  void dispose() {
    _sub?.close();
    _sub = null;
    super.dispose();
  }

  void _load() {
    final loadId = ++_loadId;
    _sub?.close();
    // autoDispose sağlayıcı okuma bitene dek kapanmasın diye geçici dinleyici tutulur.
    final sub = ref.listenManual(motivationLineProvider(widget.exerciseId), (_, _) {});
    _sub = sub;
    unawaited(_fetch(loadId, widget.exerciseId, sub));
  }

  Future<void> _fetch(
    int loadId,
    String exerciseId,
    ProviderSubscription<AsyncValue<String?>> sub,
  ) async {
    try {
      final line = await ref.read(motivationLineProvider(exerciseId).future);
      if (!mounted || loadId != _loadId) return;
      setState(() => _line = line);
    } catch (_) {
      if (!mounted || loadId != _loadId) return;
      setState(() => _line = null);
    } finally {
      sub.close();
      if (identical(_sub, sub)) _sub = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    final line = _line;
    return SizedBox(
      height: 56,
      child: line == null || line.isEmpty
          ? null
          : Center(
              child: Text(
                line,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: t.bodyFont, color: t.textMuted, fontSize: 14),
              ),
            ),
    );
  }
}
