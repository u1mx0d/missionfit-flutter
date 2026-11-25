import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/workout_providers.dart';
import '../../domain/format.dart';
import '../components/dot_grid.dart';

/// Programın ayrıntısı; "Başlat"a basılırsa true.
Future<bool> showTemplateSheet(BuildContext context, TemplateOption tpl, String levelLabel) async =>
    await showModalBottomSheet<bool>(
      context: context,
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
