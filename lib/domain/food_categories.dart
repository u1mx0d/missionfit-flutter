/// Yemek kataloğu kategori sırası ve Türkçe etiketleri. Saf Dart.
library;

/// Kategorilerin ekrandaki gösterim sırası (sunucudaki `foods.category` değerleri).
const List<String> foodCategoryOrder = [
  'fish',
  'meat',
  'main_dish',
  'soup',
  'legume',
  'vegetable',
  'fruit',
  'grain',
  'bread',
  'breakfast',
  'egg_dairy',
  'nut',
  'snack',
  'dessert',
  'fast_food',
  'drink',
  'other',
];

/// Kategori ızgarasında gösterilen 16 kategori (`'other'` ızgara altında bağlantı olarak yer alır).
const List<String> foodCategoryGridOrder = [
  'fish',
  'meat',
  'main_dish',
  'soup',
  'legume',
  'vegetable',
  'fruit',
  'grain',
  'bread',
  'breakfast',
  'egg_dairy',
  'nut',
  'snack',
  'dessert',
  'fast_food',
  'drink',
];

/// Kategori anahtarı → Türkçe görünen ad.
const Map<String, String> foodCategoryLabels = {
  'fish': 'Balık',
  'meat': 'Et',
  'main_dish': 'Ana yemek',
  'soup': 'Çorba',
  'legume': 'Baklagil',
  'vegetable': 'Sebze',
  'fruit': 'Meyve',
  'grain': 'Tahıl',
  'bread': 'Ekmek',
  'breakfast': 'Kahvaltılık',
  'egg_dairy': 'Süt-yumurta',
  'nut': 'Kuruyemiş',
  'snack': 'Atıştırmalık',
  'dessert': 'Tatlı',
  'fast_food': 'Fast food',
  'drink': 'İçecek',
  'other': 'Diğer',
};

/// Bilinmeyen kategori değerleri için güvenli Türkçe etiket ('Diğer').
String foodCategoryLabel(String category) =>
    foodCategoryLabels[category] ?? foodCategoryLabels['other']!;
