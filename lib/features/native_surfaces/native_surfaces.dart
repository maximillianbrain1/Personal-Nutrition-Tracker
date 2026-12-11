import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:hive_ce/hive.dart';
import 'package:intl/intl.dart';
import 'package:logging/logging.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/dimens.dart';
import 'package:synchronized/synchronized.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_analytics.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/domain/workout_next_set.dart';
import 'package:opennutritracker/generated/l10n.dart';

/// Absolute expiry: a snapshot cannot silently roll yesterday's food or steps
/// into a new day, including across daylight-saving transitions.
DateTime surfaceExpiry(DateTime now, int boundaryMinutes) {
  final logical = DayBoundaryCalc.logicalDayOfMinutes(now, boundaryMinutes);
  final food = DateTime(
    logical.year,
    logical.month,
    logical.day + 1,
    boundaryMinutes ~/ 60,
    boundaryMinutes % 60,
  );
  final calendar = DateTime(now.year, now.month, now.day + 1);
  final limit = now.add(const Duration(hours: 2));
  return [food, calendar, limit].reduce((a, b) => a.isBefore(b) ? a : b);
}

String surfaceProfileToken(String profile) =>
    sha256.convert(utf8.encode(profile)).toString();
bool matchesRestCommand(
  TrainingSession session,
  Map<String, dynamic> command,
  String profile,
  DateTime now,
) {
  final expected = command['expected'];
  final replacement = command['replacement'];
  if (command['profile'] != surfaceProfileToken(profile) ||
      command['session'] != session.id ||
      session.status != TrainingSessionStatus.inProgress ||
      expected is! num ||
      !expected.isFinite ||
      session.restEndsAt == null ||
      (session.restEndsAt!.millisecondsSinceEpoch - expected).abs() > 1) {
    return false;
  }
  if (replacement != null &&
      (replacement is! num ||
          !replacement.isFinite ||
          replacement <
              now.subtract(const Duration(seconds: 5)).millisecondsSinceEpoch ||
          replacement >
              now.add(const Duration(minutes: 30)).millisecondsSinceEpoch)) {
    return false;
  }
  return true;
}

class NativeSurfaces extends ChangeNotifier with WidgetsBindingObserver {
  static const channel = MethodChannel('breakscale/native-surfaces');
  final HiveDBProvider db;
  final ConfigRepository config;
  final GetKcalGoalUsecase goals;
  final TrainingRepository training;
  final WellnessRepository wellness;
  final _lock = Lock();
  final _subscriptions = <StreamSubscription<BoxEvent>>[];
  Timer? _debounce, _refresh;
  S? _strings;
  bool _started = false;
  bool available = Platform.isIOS;
  String? error;
  int _generation = 0;
  DateTime? _lastPublish;
  bool _clearedWhenDisabled = false;
  NativeSurfaces(
    this.db,
    this.config,
    this.goals,
    this.training,
    this.wellness,
  );
  bool get enabled => db.trackingBox.get('@surfaces') == 'true';
  void start(S strings) {
    final changed = _strings != strings;
    _strings = strings;
    if (_started) {
      if (changed) _schedule();
      return;
    }
    if (!Platform.isIOS) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    db.addListener(_profileChanged);
    training.addListener(_schedule);
    wellness.addListener(_schedule);
    channel.setMethodCallHandler((call) async {
      if (call.method == 'changed') _schedule();
    });
    _bind();
    _refresh = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_lastPublish == null ||
          DateTime.now().difference(_lastPublish!) >=
              const Duration(minutes: 15)) {
        _schedule();
      }
    });
    _schedule();
  }

  void _bind() {
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
    for (final box in <Box>[
      db.intakeBox,
      db.waterIntakeBox,
      db.userBox,
      db.configBox,
      db.appConfigBox,
      db.trackingBox,
    ]) {
      _subscriptions.add(box.watch().listen((_) => (_schedule())));
    }
  }

  void _profileChanged() {
    _generation++;
    _clearedWhenDisabled = false;
    _bind();
    unawaited(
      _lock.synchronized(() async {
        try {
          await channel.invokeMethod<void>('clear');
        } catch (_) {}
      }),
    );
    _schedule();
    notifyListeners();
  }

  Future<void> setEnabled(bool value) async {
    _clearedWhenDisabled = false;
    await db.trackingBox.put('@surfaces', value.toString());
    notifyListeners();
    _schedule();
  }

  void _schedule() {
    _debounce?.cancel();
    _debounce = Timer(
      const Duration(milliseconds: 150),
      () => unawaited(_lock.synchronized(_publish)),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _schedule();
  }

  Future<void> _publish() async {
    if (!_started || !Platform.isIOS) return;
    final generation = _generation, profile = db.activeProfileId;
    try {
      final capability = await channel.invokeMapMethod<String, dynamic>(
        'capability',
      );
      available =
          capability?['group'] == true && capability?['widgets'] == true;
      if (!available) {
        error = 'unavailable';
        notifyListeners();
        return;
      }
      await training.ensureLoaded();
      final commands =
          await channel.invokeListMethod<dynamic>('commands') ?? [];
      final acknowledged = <String>[];
      for (final raw in commands) {
        if (generation != _generation) return;
        if (raw is! Map) continue;
        final command = Map<String, dynamic>.from(raw);
        final id = command['id'];
        if (id is! String) continue;
        final session = training.sessions
            .where((s) => s.id == command['session'])
            .firstOrNull;
        if (session != null &&
            matchesRestCommand(session, command, profile, DateTime.now())) {
          final value = command['replacement'] as num?;
          await training.saveSession(
            session.copyWith(
              restEndsAt: value == null
                  ? null
                  : DateTime.fromMillisecondsSinceEpoch(value.round()),
              clearRestEndsAt: value == null,
            ),
          );
        }
        acknowledged.add(id);
      }
      if (acknowledged.isNotEmpty) {
        await channel.invokeMethod<void>('ack', acknowledged);
      }
      if (generation != _generation) return;
      if (!enabled) {
        if (!_clearedWhenDisabled) {
          await channel.invokeMethod<void>('clear');
          _clearedWhenDisabled = true;
        }
        error = null;
        notifyListeners();
        return;
      }
      _clearedWhenDisabled = false;
      final c = await config.getConfig();
      final now = DateTime.now();
      final s = _strings!;
      final userDBO = db.userBox.get('UserKey');
      if (userDBO == null) {
        await channel.invokeMethod<void>('clear');
        return;
      }
      final user = UserEntity.fromUserDBO(userDBO);
      final day = DayBoundaryCalc.logicalDayOfMinutes(
        now,
        c.dayStartOffsetTotalMinutes,
      );
      bool same(DateTime a, DateTime b) =>
          a.year == b.year && a.month == b.month && a.day == b.day;
      final food = db.intakeBox.values
          .where(
            (e) => same(
              DayBoundaryCalc.logicalDayOfMinutes(
                e.dateTime,
                c.dayStartOffsetTotalMinutes,
              ),
              day,
            ),
          )
          .map(IntakeEntity.fromIntakeDBO)
          .toList();
      final goal = await goals.getKcalGoal();
      final water = db.waterIntakeBox.values
          .where(
            (e) => same(
              DayBoundaryCalc.logicalDayOfMinutes(
                e.dateTime,
                c.dayStartOffsetTotalMinutes,
              ),
              day,
            ),
          )
          .fold<int>(0, (sum, e) => sum + e.amountMl);
      final healthTime = DateTime.tryParse(
        wellness.state['syncedAt'] as String? ?? '',
      );
      final health =
          wellness.enabled &&
              healthTime != null &&
              now.difference(healthTime).inMinutes <= 120
          ? wellness.days
                .where((d) => same(DateTime.parse(d['day'] as String), now))
                .firstOrNull
          : null;
      final allSessions = training.sessions;
      final loads = TrainingAnalytics.muscleLoads(allSessions, now: now);
      Map<String, String> metric(String label, String value) => {
        'label': label,
        'value': value,
      };
      String total(double Function(IntakeEntity) get) => food.isEmpty
          ? '—'
          : food.fold<double>(0, (sum, e) => sum + get(e)).round().toString();
      final sections = {
        'daily': [
          metric(
            s.kcalLabel,
            '${food.any((e) => e.meal.nutriments.energyPerUnit == null) ? '—' : total((e) => e.totalKcal)} / ${goal.round()}',
          ),
          metric(s.proteinLabel, '${food.any((e) => e.meal.nutriments.proteins100 == null) ? '—' : total((e) => e.totalProteinsGram)} g'),
          metric(s.carbsLabel, '${food.any((e) => e.meal.nutriments.carbohydrates100 == null) ? '—' : total((e) => e.totalCarbsGram)} g'),
          metric(s.fatLabel, '${food.any((e) => e.meal.nutriments.fat100 == null) ? '—' : total((e) => e.totalFatsGram)} g'),
        ],
        'hydration': [
          metric(
            s.settingsWaterGoalLabel,
            '$water / ${c.effectiveDailyWaterGoalMl(user.gender, caloriesProfile: user.caloriesProfile)} mL',
          ),
        ],
        'steps': [metric(s.wellnessSteps, health?['steps']?.toString() ?? '—')],
        'recovery': [
          metric(
            s.trainingHighLoad,
            loads.values.any((l) => l.lastTrainedAt != null)
                ? loads.values.where((l) => l.level == 2).length.toString()
                : '—',
          ),
          metric(s.trainingRecoveryEstimate, s.trainingRecoveryExplanation),
        ],
        'workouts': [
          for (final workout
              in allSessions
                  .where((w) => w.status == TrainingSessionStatus.completed)
                  .take(3))
            metric(workout.name, DateFormat.Md().format(workout.startedAt)),
        ],
      };
      final active = allSessions
          .where(
            (w) =>
                w.status == TrainingSessionStatus.inProgress &&
                now.difference(w.startedAt).inHours < 8,
          )
          .firstOrNull;
      final next = active == null
          ? null
          : findNextTrainingSet(active.exercises);
      final workout = active == null
          ? null
          : {
              'id': active.id,
              'title': active.name,
              'exercise': next == null
                  ? s.trainingFinish
                  : active.exercises[next.exerciseIndex].exercise.name,
              'progress':
                  '${active.exercises.expand((e) => e.sets).where((set) => set.status == TrainingSetStatus.completed).length} / ${active.exercises.expand((e) => e.sets).length}',
              'restEnd': active.restEndsAt?.millisecondsSinceEpoch,
              'restLabel': s.trainingRestTimer,
              'skipLabel': s.trainingSkipRest,
              'refreshLabel': s.nativeRefresh,
            };
      if (generation != _generation || profile != db.activeProfileId) return;
      await channel.invokeMethod<void>('publish', {
        'profile': surfaceProfileToken(profile),
        'snapshot': jsonEncode({
          'generatedAt': now.millisecondsSinceEpoch / 1000,
          'expiresAt':
              surfaceExpiry(
                now,
                c.dayStartOffsetTotalMinutes,
              ).millisecondsSinceEpoch /
              1000,
          'sections': sections,
          'refreshLabel': s.nativeRefresh,
          'title': 'Breakscale',
        }),
        'workout': workout,
      });
      _lastPublish = now;
      error = null;
      notifyListeners();
    } catch (e, stackTrace) {
      Logger('NativeSurfaces').warning('Native surface publish failed', e, stackTrace);
      if (!_started) return;
      error = 'unavailable';
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _generation++;
    _debounce?.cancel();
    _refresh?.cancel();
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    if (_started) {
      WidgetsBinding.instance.removeObserver(this);
      db.removeListener(_profileChanged);
      training.removeListener(_schedule);
      wellness.removeListener(_schedule);
      channel.setMethodCallHandler(null);
    }
    _started = false;
    super.dispose();
  }
}

class NativeSurfacesTile extends StatelessWidget {
  const NativeSurfacesTile({super.key});
  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS || !locator.isRegistered<NativeSurfaces>()) {
      return const SizedBox.shrink();
    }
    final service = locator<NativeSurfaces>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = isDark ? AppPalette.dark : AppPalette.light;
    return Semantics(
      identifier: 'profile-native-surfaces',
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(
          horizontal: Dimens.spacing16,
          vertical: Dimens.spacing4,
        ),
        leading: Icon(Icons.widgets_rounded, color: palette.textMuted),
        title: Text(
          S.of(context).nativeTitle,
          style: Theme.of(context).textTheme.titleMedium,
        ),
        trailing: Icon(Icons.chevron_right_rounded, color: palette.textMuted),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute<void>(
            builder: (_) => NativeSurfacesScreen(service: service),
          ),
        ),
      ),
    );
  }
}

class NativeSurfacesScreen extends StatelessWidget {
  final NativeSurfaces service;
  const NativeSurfacesScreen({super.key, required this.service});
  @override
  Widget build(BuildContext context) {
    final s = S.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(s.nativeTitle)),
      body: ListenableBuilder(
        listenable: service,
        builder: (c, _) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(s.nativeExplain),
            if (!service.available || service.error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(s.nativeUnavailable),
              ),
            Semantics(
              identifier: 'native-enable',
              child: SwitchListTile(
                title: Text(s.nativeEnabled),
                value: service.enabled,
                onChanged: service.available
                    ? (v) => service.setEnabled(v)
                    : null,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
