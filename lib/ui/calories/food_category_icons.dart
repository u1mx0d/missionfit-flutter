import 'package:material_ui/material_ui.dart';

/// Yemek kategorisi → Material çizgi ikonu (emoji yok).
const Map<String, IconData> foodCategoryIcons = {
  'fish': Icons.set_meal_outlined,
  'meat': Icons.kebab_dining_outlined,
  'main_dish': Icons.dinner_dining_outlined,
  'soup': Icons.soup_kitchen_outlined,
  'legume': Icons.rice_bowl_outlined,
  'vegetable': Icons.grass_outlined,
  'fruit': Icons.eco_outlined,
  'grain': Icons.grain_outlined,
  'bread': Icons.bakery_dining_outlined,
  'breakfast': Icons.breakfast_dining_outlined,
  'egg_dairy': Icons.egg_outlined,
  'nut': Icons.spa_outlined,
  'snack': Icons.cookie_outlined,
  'dessert': Icons.cake_outlined,
  'fast_food': Icons.fastfood_outlined,
  'drink': Icons.local_drink_outlined,
  'other': Icons.category_outlined,
};

/// Bilinmeyen kategoriler için varsayılan çizgi ikon.
IconData foodCategoryIcon(String category) =>
    foodCategoryIcons[category] ?? Icons.category_outlined;
