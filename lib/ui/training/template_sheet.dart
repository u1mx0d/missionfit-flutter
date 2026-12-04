import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/workout_providers.dart';
import '../../domain/format.dart';
import '../../domain/turkish_text.dart';
import '../components/dot_grid.dart';
import '../theme/mf_theme.dart';

/// Hazır programların gruplu listesi; "Başlat" seçilen programı döndürür (kapatılırsa null).
Future<TemplateOption?> showTemplatesSheet(BuildContext context) =>
    showModalBottomSheet<TemplateOption>(
      context: context,
      // Kök navigatörde: kabuğun yüzen alt barı pencereyi örtmesin.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: mf(context).surface,
      builder: (_) => const _TemplatesSheet(),
    );

/// Programın ayrıntısı; "Başlat"a basılırsa true.
Future<bool> showTemplateSheet(BuildContext context, TemplateOption tpl, String levelLabel) async =>
    await showModalBottomSheet<bool>(
      context: context,
      // Kök navigatörde: kabuğun yüzen alt barı pencereyi örtmesin.
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: mf(context).surface,
      builder: (_) => _TemplateSheet(tpl: tpl, levelLabel: levelLabel),
    ) ??
    false;

String _targetLabel(TemplateExerciseLine e) {
  if (e.reps != null) return '${e.sets} × ${e.reps}';
  if (e.durationSeconds != null) return '${e.sets} × ${formatDuration(e.durationSeconds!)}';
  return '${e.sets} set';
}

class _TemplateSheet extends ConsumerWidget {
  const _TemplateSheet({required this.tpl, required this.levelLabel});
  final TemplateOption tpl;
  final String levelLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final exercises = ref.watch(templateExercisesProvider(tpl.id));
    final title = displayTemplateName(tpl.nameTr, levelLabel);
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: t.text,
                          fontFamily: t.displayFont,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$levelLabel · ${tpl.exerciseCount} hareket',
                        style: TextStyle(color: t.textMuted, fontSize: 13),
                      ),
                      if (tpl.description.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          tpl.description,
                          style: TextStyle(color: t.text, fontSize: 15, height: 1.4),
                        ),
                      ],
                      const SizedBox(height: 12),
                      switch (exercises) {
                        AsyncData(:final value) => Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final e in value)
                              Container(
                                padding: const EdgeInsets.symmetric(vertical: 12),
                                decoration: BoxDecoration(
                                  border: Border(bottom: BorderSide(color: t.border)),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        e.nameTr,
                                        style: TextStyle(color: t.text, fontSize: 15),
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Text(
                                      _targetLabel(e),
                                      style: TextStyle(color: t.textMuted, fontSize: 14),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        AsyncError() => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 16),
                          child: Text(
                            'Hareketler yüklenemedi.',
                            style: TextStyle(color: t.textMuted, fontSize: 14),
                          ),
                        ),
                        _ => const Padding(
                          padding: EdgeInsets.symmetric(vertical: 16),
                          child: Center(
                            child: SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        ),
                      },
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(t.radius)),
                  backgroundColor: t.accent,
                  foregroundColor: t.onAccent,
                ),
                child: const Text('Başlat', style: TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TemplatesSheet extends ConsumerWidget {
  const _TemplatesSheet();

  static const _levelOrder = ['beginner', 'intermediate', 'advanced'];
  static const _levels = {'beginner': 'Başlangıç', 'intermediate': 'Orta', 'advanced': 'İleri'};

  List<({String label, List<TemplateOption> items})> _groupTemplates(List<TemplateOption> list) {
    final byLevel = <String, List<TemplateOption>>{};
    for (final tpl in list) {
      (byLevel[tpl.level] ??= []).add(tpl);
    }
    final groups = <({String label, List<TemplateOption> items})>[];
    for (final key in _levelOrder) {
      final items = byLevel.remove(key);
      if (items != null) groups.add((label: _levels[key]!, items: items));
    }
    for (final e in byLevel.entries) {
      groups.add((label: e.key, items: e.value));
    }
    return groups;
  }

  Widget _templateRow(BuildContext context, MfTheme t, TemplateOption tpl, String levelLabel) {
    final title = displayTemplateName(tpl.nameTr, levelLabel);
    return Semantics(
      button: true,
      label: '$title, $levelLabel, ${tpl.exerciseCount} hareket. Ayrıntılar',
      excludeSemantics: true,
      child: InkWell(
        onTap: () async {
          if (await showTemplateSheet(context, tpl, levelLabel) && context.mounted) {
            Navigator.of(context).pop(tpl);
          }
        },
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(color: t.text, fontSize: 16, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${tpl.exerciseCount} hareket',
                style: TextStyle(color: t.textMuted, fontSize: 13),
              ),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right_rounded, color: t.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = mf(context);
    final mono = t.family == ThemeFamily.mono;
    final templates = ref.watch(workoutTemplatesProvider);
    final list = templates.value;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.85;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                mono ? turkishUpper('Hazır programlar') : 'Hazır programlar',
                style: TextStyle(
                  color: t.text,
                  fontFamily: t.displayFont,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              Flexible(
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (list == null && templates.isLoading)
                        const Padding(
                          padding: EdgeInsets.all(16),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (list == null && templates.hasError)
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 8,
                          children: [
                            Semantics(
                              liveRegion: true,
                              child: Text(
                                'Hazır programlar yüklenemedi.',
                                style: TextStyle(color: t.textMuted, fontSize: 14),
                              ),
                            ),
                            TextButton(
                              onPressed: () => ref.invalidate(workoutTemplatesProvider),
                              style: TextButton.styleFrom(
                                minimumSize: const Size(48, 48),
                                foregroundColor: t.text,
                              ),
                              child: const Text('Tekrar dene'),
                            ),
                          ],
                        )
                      else if (list == null || list.isEmpty)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Text(
                            'Hazır programlar internete bağlanınca gelir.',
                            style: TextStyle(color: t.textMuted, fontSize: 14),
                          ),
                        )
                      else
                        for (final group in _groupTemplates(list)) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 12, bottom: 4),
                            child: Semantics(
                              header: true,
                              child: Text(
                                mono ? turkishUpper(group.label) : group.label,
                                style: TextStyle(
                                  color: t.textMuted,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.2,
                                ),
                              ),
                            ),
                          ),
                          for (final tpl in group.items) _templateRow(context, t, tpl, group.label),
                        ],
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
