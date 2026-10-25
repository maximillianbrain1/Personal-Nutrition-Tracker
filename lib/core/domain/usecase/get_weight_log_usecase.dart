import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';

import 'package:opennutritracker/core/data/repository/weight_log_repository.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';

class GetWeightLogUsecase {
  final WeightLogRepository _weightLogRepository;

  GetWeightLogUsecase(this._weightLogRepository);

  Future<List<WeightLogEntity>> getAllEntries() async {
    final before = locator.isRegistered<WellnessRepository>()
        ? locator<WellnessRepository>().db.activeProfileId
        : null;
    final manual = await _weightLogRepository.getAllEntries();
    if (!locator.isRegistered<WellnessRepository>()) return manual;
    final wellness = locator<WellnessRepository>();
    if (before != wellness.db.activeProfileId) return [];
    return mergeHealthWeights(
      manual,
      wellness.days,
      (wellness.state['hiddenWeights'] as List? ?? []).cast<String>(),
    );
  }

  Future<List<WeightLogEntity>> getEntriesInRange(
    DateTime from,
    DateTime to,
  ) async {
    return (await getAllEntries())
        .where((entry) => !entry.date.isBefore(from) && !entry.date.isAfter(to))
        .toList();
  }
}

/// Manual measurements always win a same-day collision. Health readings are a
/// view of the encrypted cache, so clearing health never erases a manual entry.
List<WeightLogEntity> mergeHealthWeights(
  List<WeightLogEntity> manual,
  List<Map<String, dynamic>> days,
  List<String> hidden,
) {
  String key(DateTime d) => '${d.year}-${d.month}-${d.day}';
  final existing = manual.map((e) => key(e.date)).toSet();
  final result = manual.toList();
  for (final day in days) {
    final date = DateTime.tryParse(day['day'] as String? ?? '');
    final weight = day['weightKg'] as num?;
    if (date == null ||
        weight == null ||
        !weight.isFinite ||
        weight <= 0 ||
        hidden.contains(key(date)) ||
        !existing.add(key(date))) {
      continue;
    }
    result.add(
      WeightLogEntity(
        date: date,
        weightKg: weight.toDouble(),
        fromHealth: true,
      ),
    );
  }
  return result;
}
