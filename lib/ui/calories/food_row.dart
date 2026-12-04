import 'package:material_ui/material_ui.dart';

import '../../app/food_providers.dart';
import '../../domain/food.dart';
import '../../domain/format.dart';
import '../components/dot_grid.dart';

/// Bir yemek satırı ya da varsayılan seçim için miktar + birim ikilisi.
typedef Portion = ({double amount, AmountUnit unit});

/// Yemeğin varsayılan miktarı: porsiyon gramı tanımlıysa 1 porsiyon, yoksa 100 g.
Portion defaultPortion(FoodItem item) => item.per100.defaultServingGrams > 0
    ? (amount: 1.0, unit: AmountUnit.serving)
    : (amount: 100.0, unit: AmountUnit.g);

/// Miktar ve birimi Türkçe etikete çevirir; tek porsiyonda katalog etiketini yeğler.
String portionLabel(FoodItem? item, double amount, AmountUnit unit) {
  if (unit == AmountUnit.serving && amount == 1 && item != null && item.servingLabel.isNotEmpty) {
    return item.servingLabel;
  }
  final n = formatAmount(amount);
  return switch (unit) {
    AmountUnit.g => '$n g',
    AmountUnit.serving => '$n porsiyon',
    AmountUnit.piece => '$n adet',
  };
}

/// Katalog veya arama yemeği için varsayılan porsiyon alt yazısını üretir.
String defaultPortionSubtitle(FoodItem item) {
  final portion = defaultPortion(item);
  final calc = foodEntryCalc(item.per100, portion.amount, portion.unit);
  final kcal = calc is FoodCalcOk ? calc.values.kcal : item.per100.kcalPer100g;
  return '${portionLabel(item, portion.amount, portion.unit)} · ${formatInt(kcal)} kcal';
}

/// Son yedikler, kategori ve arama listelerinde kullanılan ortak yemek satırı.
class FoodRow extends StatelessWidget {
  const FoodRow({
    super.key,
    this.rowKey,
    this.addKey,
    required this.title,
    required this.subtitle,
    required this.quickAddLabel,
    required this.busy,
    required this.justAdded,
    required this.onTap,
    required this.onQuickAdd,
    this.onLongPress,
  });

  final Key? rowKey;
  final Key? addKey;
  final String title;
  final String subtitle;
  final String quickAddLabel;
  final bool busy;
  final bool justAdded;
  final VoidCallback onTap;
  final VoidCallback onQuickAdd;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final t = mf(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border.withValues(alpha: 0.5))),
      ),
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              key: rowKey,
              onTap: busy ? null : onTap,
              onLongPress: busy ? null : onLongPress,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 52),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        title,
                        style: TextStyle(color: t.text, fontSize: 15, fontWeight: FontWeight.w500),
                      ),
                      const SizedBox(height: 2),
                      Text(subtitle, style: TextStyle(color: t.textMuted, fontSize: 13)),
                    ],
                  ),
                ),
              ),
            ),
          ),
          Semantics(
            button: true,
            label: justAdded ? 'Eklendi' : quickAddLabel,
            excludeSemantics: true,
            child: IconButton(
              key: addKey,
              onPressed: busy ? null : onQuickAdd,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
              padding: EdgeInsets.zero,
              icon: Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: justAdded ? t.accent : null,
                  border: justAdded ? null : Border.all(color: t.border),
                ),
                child: Icon(
                  justAdded ? Icons.check : Icons.add,
                  size: 18,
                  color: justAdded ? t.onAccent : t.text,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
