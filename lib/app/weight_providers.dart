import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/weight/weight_repository.dart';
import '../domain/weight_trend.dart';
import 'profile_controller.dart';
import 'providers.dart';
import 'today_provider.dart';

// UI katmanı veri katmanını içe aktaramaz; tartı modeli ve deposu buradan açılır.
export '../data/weight/weight_repository.dart' show WeightRepository;
export '../domain/weight_trend.dart' show WeightEntry;

final weightRepositoryProvider = Provider<WeightRepository>(
  (ref) => WeightRepository(
    ref.watch(databaseProvider),
    ref.watch(outboxProvider),
    ref.watch(profileRepositoryProvider),
    userId: ref.watch(signedInUserIdProvider),
    clock: ref.watch(clockProvider),
  ),
);

/// Kullanıcının tüm tartı kayıtları (tarih artan).
final weightEntriesProvider = StreamProvider<List<WeightEntry>>((ref) {
  final userId = ref.watch(signedInUserIdProvider);
  if (userId == null) return Stream.value(const []);
  return ref.watch(weightRepositoryProvider).watchAll();
});
