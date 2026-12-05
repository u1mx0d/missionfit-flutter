import 'package:material_ui/material_ui.dart';

import '../components/dot_grid.dart';

/// Bugün ekranındaki "Gidişat" bölüm başlığı: display font 20 w700 + sağa uzanan 1 px çizgi.
class GidisatHeader extends StatelessWidget {
  const GidisatHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Semantics(
      header: true,
      child: Row(
        children: [
          Text(
            'Gidişat',
            style: TextStyle(
              color: t.text,
              fontFamily: t.displayFont,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              height: 1.2,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: ColoredBox(color: t.border, child: const SizedBox(height: 1)),
          ),
        ],
      ),
    );
  }
}
