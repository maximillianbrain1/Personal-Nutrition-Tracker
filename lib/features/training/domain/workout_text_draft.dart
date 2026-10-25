import 'package:opennutritracker/features/training/domain/training_models.dart';

/// An uncommitted prescription; this type cannot represent completed sets.
class WorkoutTextItem {
  final String exercise;
  final int sets, reps;
  final double? loadKg;
  final LoadConvention? convention;
  const WorkoutTextItem(
    this.exercise,
    this.sets,
    this.reps,
    this.loadKg,
    this.convention,
  );

  static List<WorkoutTextItem> decode(Map<String, dynamic> response) {
    final rows = response['exercises'];
    if (rows is! List || rows.isEmpty || rows.length > 30) {
      throw const FormatException('Invalid workout');
    }
    return rows.map((raw) {
      if (raw is! Map) throw const FormatException('Invalid exercise');
      final name = raw['exercise'];
      final sets = raw['sets'];
      final reps = raw['reps'];
      final weight = raw['weight'];
      final unit = raw['unit'];
      if (name is! String ||
          name.trim().isEmpty ||
          name.length > 200 ||
          sets is! int ||
          sets < 1 ||
          sets > 30 ||
          reps is! int ||
          reps < 1 ||
          reps > 1000 ||
          weight != null &&
              (weight is! num ||
                  !weight.isFinite ||
                  weight < 0 ||
                  weight > 2000 ||
                  !['kg', 'lb'].contains(unit))) {
        throw const FormatException('Specify sets, reps and weight units');
      }
      final convention = LoadConvention.values
          .where((value) => value.name == raw['loadConvention'])
          .firstOrNull;
      return WorkoutTextItem(
        name.trim(),
        sets,
        reps,
        weight == null
            ? null
            : (weight as num).toDouble() * (unit == 'lb' ? 0.45359237 : 1),
        convention,
      );
    }).toList();
  }
}
