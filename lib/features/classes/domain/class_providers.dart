import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/class_repo.dart';

final rideProvider = Provider.family<Ride?, String>((ref, id) {
  final rides = ref.watch(classesProvider).asData?.value;
  return rides?.where((r) => r.id == id).firstOrNull;
});
