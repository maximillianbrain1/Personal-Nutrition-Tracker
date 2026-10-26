import 'dart:convert';
import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';
import 'package:opennutritracker/features/household_sharing/domain/household_template.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';

/// A selected, portable routine definition, optionally accompanied by the
/// selected workout's set results. No profile, health IDs, notes, dates, local
/// paths or diary/activity records cross this boundary.
class TrainingShare {
  static const maxBytes = 256 * 1024;
  final HouseholdTemplate template;
  final List<List<Map<String, dynamic>>>? results;
  final List<List<double?>>? targetLoads;
  TrainingShare._(this.template, this.results, [this.targetLoads]);
  factory TrainingShare.routine(TrainingRoutine routine) => TrainingShare.decode(jsonEncode({
    'format': 'breakscale-training', 'version': 1,
    'template': HouseholdTemplate.fromRoutine(routine).toJson(),
    if (routine.exercises.any((e)=>e.sets.any((s)=>s.targetLoadKg!=null)))
      'targetLoads': [for (final e in routine.exercises) [for (final s in e.sets) s.targetLoadKg]],
  }));
  factory TrainingShare.workout(TrainingSession session) {
    final routine = TrainingRoutine(
      id: const Uuid().v4(),
      name: session.name,
      exercises: session.exercises
          .map(
            (e) => RoutineExercise(
              id: const Uuid().v4(),
              exercise: e.exercise,
              groupId: e.groupId,
              sets: e.sets
                  .map(
                    (s) => TrainingSet(
                      id: const Uuid().v4(),
                      type: s.type,
                      targetRepsMin: s.reps ?? s.targetRepsMin,
                      targetRepsMax: s.reps ?? s.targetRepsMax,
                      restSeconds: s.restSeconds,
                      targetLoadKg: s.targetLoadKg,
                    ),
                  )
                  .toList(),
            ),
          )
          .toList(),
    );
    return TrainingShare.decode(
      jsonEncode({
        'format': 'breakscale-training',
        'version': 1,
        'template': HouseholdTemplate.fromRoutine(routine).toJson(),
        if (routine.exercises.any(
          (e) => e.sets.any((s) => s.targetLoadKg != null),
        ))
          'targetLoads': [
            for (final e in routine.exercises)
              [for (final s in e.sets) s.targetLoadKg],
          ],
        'results': [
          for (final exercise in session.exercises)
            [
              for (final set in exercise.sets)
                {
                  'status': set.status.name,
                  'reps': set.reps,
                  'loadKg': set.loadKg,
                  'durationSeconds': set.durationSeconds,
                  'distanceMeters': set.distanceMeters,
                  'rir': set.repsInReserve,
                  'rpe': set.rpe,
                },
            ],
        ],
      }),
    );
  }
  Map<String, dynamic> toJson() => {
    'format': 'breakscale-training',
    'version': 1,
    'template': template.toJson(),
    if (results != null) 'results': results,
    if (targetLoads != null) 'targetLoads': targetLoads,
  };
  String encode() {
    final value = jsonEncode(toJson());
    if (utf8.encode(value).length > maxBytes) {
      throw const FormatException('Training share is too large');
    }
    return value;
  }

  String? get portableLink {
    final text =
        'breakscale://share?data=${base64UrlEncode(utf8.encode(encode())).replaceAll('=', '')}';
    return text.length <= 8192 ? text : null;
  }

  String get sharingCode =>
      targetLoads == null ? jsonEncode(template.toJson()) : encode();

  /// Stable across new sharing envelopes, object key order and sender IDs.
  /// Existing imported IDs are retained on conflict, preserving local edits.
  String get fingerprint => sha256
      .convert(
        utf8.encode(
          jsonEncode(
            _canonical({
              'title': template.title,
              'content': template.toJson()['content'],
              if (targetLoads != null) 'targetLoads': targetLoads,
            }),
          ),
        ),
      )
      .toString();
  String get importedRoutineId =>
      const Uuid().v5(Namespace.url.value, 'breakscale-training:$fingerprint');
  TrainingRoutine asRoutine({bool anotherCopy = false}) {
    final routine = template.toRoutine();
    return routine.copyWith(
      id: anotherCopy ? const Uuid().v4() : importedRoutineId,
      exercises: [
        for (var i = 0; i < routine.exercises.length; i++)
          routine.exercises[i].copyWith(
            sets: [
              for (var j = 0; j < routine.exercises[i].sets.length; j++)
                routine.exercises[i].sets[j].copyWith(
                  targetLoadKg: targetLoads?[i][j],
                ),
            ],
          ),
      ],
    );
  }

  factory TrainingShare.decode(String input) {
    if (input.length > 400000) {
      throw const FormatException('Training share is too large');
    }
    var source = input.trim();
    if (source.startsWith('breakscale:')) {
      final uri = Uri.tryParse(source);
      if (uri == null ||
          uri.scheme != 'breakscale' ||
          uri.host != 'share' ||
          uri.userInfo.isNotEmpty ||
          uri.hasPort ||
          uri.path.isNotEmpty ||
          uri.fragment.isNotEmpty ||
          uri.queryParametersAll.length != 1 ||
          uri.queryParametersAll['data']?.length != 1) {
        throw const FormatException('Invalid training link');
      }
      final data = uri.queryParameters['data']!;
      if (data.length > 350000 ||
          !RegExp(r'^[A-Za-z0-9_-]+={0,2}$').hasMatch(data)) {
        throw const FormatException('Invalid training link');
      }
      source = utf8.decode(
        base64Url.decode(base64Url.normalize(data)),
        allowMalformed: false,
      );
    }
    if (utf8.encode(source).length > maxBytes) {
      throw const FormatException('Training share is too large');
    }
    _checkNesting(source);
    final decoded = jsonDecode(source);
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Invalid training share');
    }
    final Map<String, dynamic> json;
    if (decoded['format'] == null) {
      json = {
        'format': 'breakscale-training',
        'version': 1,
        'template': decoded,
      };
    } else {
      json = decoded;
    }
    if (json.keys.any(
          (k) => !{
            'format',
            'version',
            'template',
            'results',
            'targetLoads',
          }.contains(k),
        ) ||
        json['format'] != 'breakscale-training' ||
        json['version'] != 1 ||
        json['template'] is! Map<String, dynamic>) {
      throw const FormatException('Unsupported training share');
    }
    final template = HouseholdTemplate.fromJson(
      json['template'] as Map<String, dynamic>,
    );
    if (template.kind != HouseholdTemplateKind.routine) {
      throw const FormatException('Expected a routine');
    }
    final rawLoads = json['targetLoads'];
    List<List<double?>>? targetLoads;
    if (rawLoads != null) {
      final exercises = template.toJson()['content']['exercises'] as List;
      if (rawLoads is! List || rawLoads.length != exercises.length) {
        throw const FormatException('Invalid targets');
      }
      targetLoads = [];
      for (var i = 0; i < rawLoads.length; i++) {
        final row = rawLoads[i];
        if (row is! List || row.length != (exercises[i]['sets'] as List).length) {
          throw const FormatException('Invalid targets');
        }
        final values = <double?>[];
        for (final v in row) {
          if (v != null && (v is! num || !v.isFinite || v < 0 || v > 2000)) {
            throw const FormatException('Invalid target load');
          }
          values.add((v as num?)?.toDouble());
        }
        targetLoads.add(List.unmodifiable(values));
      }
      if (!targetLoads.expand((e) => e).any((v) => v != null)) {
        targetLoads = null;
      }
    }
    final raw = json['results'];
    List<List<Map<String, dynamic>>>? results;
    if (raw != null) {
      final exercises = template.toJson()['content']['exercises'] as List;
      if (raw is! List || raw.length != exercises.length) {
        throw const FormatException('Invalid workout results');
      }
      results = [];
      for (var i = 0; i < raw.length; i++) {
        final sets = raw[i];
        if (sets is! List ||
            sets.length != (exercises[i]['sets'] as List).length) {
          throw const FormatException('Invalid workout results');
        }
        final parsed = <Map<String, dynamic>>[];
        for (final set in sets) {
          if (set is! Map<String, dynamic> ||
              set.keys.any(
                (k) => !{
                  'status',
                  'reps',
                  'loadKg',
                  'durationSeconds',
                  'distanceMeters',
                  'rir',
                  'rpe',
                }.contains(k),
              ) ||
              !TrainingSetStatus.values.any((s) => s.name == set['status'])) {
            throw const FormatException('Invalid workout set');
          }
          for (final entry in {
            'reps': 10000.0,
            'loadKg': 2000.0,
            'durationSeconds': 86400.0,
            'distanceMeters': 1000000.0,
            'rir': 10.0,
            'rpe': 10.0,
          }.entries) {
            final v = set[entry.key];
            if (v != null &&
                (v is! num ||
                    !v.isFinite ||
                    v < 0 ||
                    v > entry.value ||
                    entry.key == 'reps' && v != v.round() ||
                    entry.key == 'rpe' && v < 1)) {
              throw const FormatException('Invalid workout quantity');
            }
          }
          parsed.add(Map<String, dynamic>.unmodifiable(set));
        }
        results.add(List.unmodifiable(parsed));
      }
    }
    return TrainingShare._(
      template,
      results == null ? null : List.unmodifiable(results),
      targetLoads == null ? null : List.unmodifiable(targetLoads),
    );
  }
}

Object? _canonical(Object? value) {
  if (value is Map) {
    final keys = value.keys.cast<String>().toList()..sort();
    return {for (final k in keys) k: _canonical(value[k])};
  }
  if (value is List) return value.map(_canonical).toList();
  return value;
}

void _checkNesting(String text) {
  var depth = 0;
  var string = false, escape = false;
  for (final rune in text.runes) {
    if (string) {
      if (escape) {
        escape = false;
      } else if (rune == 92) {
        escape = true;
      } else if (rune == 34) {
        string = false;
      }
      continue;
    }
    if (rune == 34) {
      string = true;
    } else if (rune == 123 || rune == 91) {
      depth++;
      if (depth > 16) {
        throw const FormatException('Training share is too deeply nested');
      }
    } else if (rune == 125 || rune == 93) {
      depth--;
      if (depth < 0) throw const FormatException('Invalid JSON structure');
    }
  }
  if (depth != 0 || string) {
    throw const FormatException('Invalid JSON structure');
  }
}
