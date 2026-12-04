import 'package:material_ui/material_ui.dart';

import '../../app/task_providers.dart' show TaskItem;
import '../components/dot_grid.dart';

/// Görev ekleme / düzenleme alt penceresi (Görev 6'da doldurulacak yer tutucu).
// TODO(task-6): Görev ekleme ve düzenleme formunu uygula.
Future<void> showTaskEditSheet(BuildContext context, {TaskItem? existing}) =>
    showModalBottomSheet<void>(
      context: context,
      // Kök navigatörde: kabuğun yüzen alt barı pencereyi örtmesin.
      useRootNavigator: true,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: mf(context).surface,
      builder: (ctx) {
        final t = mf(ctx);
        return SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
            child: Text(
              existing == null ? 'Görev ekle' : existing.def.title,
              style: TextStyle(color: t.text, fontSize: 16, fontWeight: FontWeight.w600),
            ),
          ),
        );
      },
    );
