import 'dart:convert';
import 'package:opennutritracker/core/data/data_source/config_data_source.dart';
import 'package:opennutritracker/core/data/data_source/intake_data_source.dart';
import 'package:opennutritracker/core/data/data_source/tracked_day_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_data_source.dart';
import 'package:opennutritracker/core/data/data_source/user_data_source.dart';
import 'package:opennutritracker/core/data/dbo/config_dbo.dart';
import 'package:opennutritracker/core/data/data_source/user_activity_dbo.dart';
import 'package:opennutritracker/core/data/dbo/intake_dbo.dart';
import 'package:opennutritracker/core/data/dbo/tracked_day_dbo.dart';
import 'package:opennutritracker/core/data/dbo/user_dbo.dart';
import 'package:opennutritracker/core/data/repository/config_repository.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/core/data/repository/tracked_day_repository.dart';
import 'package:opennutritracker/core/data/repository/user_activity_repository.dart';
import 'package:opennutritracker/core/data/repository/user_repository.dart';
import 'package:opennutritracker/core/domain/entity/intake_entity.dart';
import 'package:opennutritracker/core/domain/entity/profile_entity.dart';
import 'package:opennutritracker/core/domain/usecase/add_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_kcal_goal_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_macro_goal_usecase.dart';
import 'package:opennutritracker/core/utils/calc/day_boundary_calc.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/core/utils/id_generator.dart';
import 'package:opennutritracker/core/utils/scoped_hive_db_provider.dart';
import 'package:opennutritracker/features/adaptive_nutrition/adaptive_repository.dart';

class ProfileIntakeTarget {
  final ProfileEntity profile;
  final IntakeEntity intake;

  const ProfileIntakeTarget({required this.profile, required this.intake});
}

enum ProfileIntakeWriteStatus { logged, alreadyLogged, skipped, failed }

class ProfileIntakeWriteResult {
  final ProfileIntakeTarget target;
  final ProfileIntakeWriteStatus status;
  final Object? error;

  const ProfileIntakeWriteResult(this.target, this.status, {this.error});

  bool get succeeded =>
      status == ProfileIntakeWriteStatus.logged ||
      status == ProfileIntakeWriteStatus.alreadyLogged;
}

class HouseholdIntakeWriteResult {
  final List<ProfileIntakeWriteResult> results;

  const HouseholdIntakeWriteResult(this.results);

  bool get allSucceeded =>
      results.isNotEmpty && results.every((r) => r.succeeded);
  List<ProfileIntakeWriteResult> get failed =>
      results.where((r) => !r.succeeded).toList(growable: false);
}

/// Copies logged intakes into one or more *other* profiles.
///
/// Each target profile keeps its own isolated box-set, so this opens the
/// target's boxes scoped (without making it active) and reuses the normal
/// add-intake + update-tracked-day flow against them. The intake is
/// duplicated with a fresh id; the source profile keeps its own copy.
class SendIntakeToProfilesUsecase {
  final HiveDBProvider _hiveDBProvider;

  SendIntakeToProfilesUsecase(this._hiveDBProvider);

  /// Writes independently-sized intake snapshots to their destination
  /// profiles without changing the globally active profile.
  ///
  /// Hive cannot transact across isolated profile boxes. Targets therefore
  /// commit sequentially and report per-profile outcomes. Stable intake ids
  /// make retries idempotent; tracked-day totals are reconciled from the
  /// profile's actual intakes on every attempt, including a retry after a
  /// previous write stopped between the intake and summary writes.
  Future<HouseholdIntakeWriteResult> sendIntakesToProfiles(
    List<ProfileIntakeTarget> targets,
  ) async {
    final results = <ProfileIntakeWriteResult>[];
    for (final target in targets) {
      try {
        results.add(await _writeTarget(target));
      } on Object catch (error) {
        results.add(
          ProfileIntakeWriteResult(
            target,
            ProfileIntakeWriteStatus.failed,
            error: error,
          ),
        );
      }
    }
    return HouseholdIntakeWriteResult(results);
  }

  Future<ProfileIntakeWriteResult> _writeTarget(
    ProfileIntakeTarget target,
  ) async {
    final active = target.profile.id == _hiveDBProvider.activeProfileId;
    if (active) {
      return _writeToProvider(target, _hiveDBProvider);
    }

    final suffix = target.profile.boxSuffix;
    final scoped = await _openScoped(suffix);
    try {
      return await _writeToProvider(target, scoped);
    } finally {
      await _closeScoped(suffix);
    }
  }

  Future<ProfileIntakeWriteResult> _writeToProvider(
    ProfileIntakeTarget target,
    HiveDBProvider provider,
  ) async {
    final userRepository = UserRepository(UserDataSource(provider));
    if (!await userRepository.hasUserData()) {
      return ProfileIntakeWriteResult(target, ProfileIntakeWriteStatus.skipped);
    }

    final intakeRepository = IntakeRepository(IntakeDataSource(provider));
    final trackedDayRepository = TrackedDayRepository(
      TrackedDayDataSource(provider),
    );
    final addTrackedDay = AddTrackedDayUsecase(trackedDayRepository);
    final configRepository = ConfigRepository(ConfigDataSource(provider));
    final getKcalGoal = GetKcalGoalUsecase(
      userRepository,
      configRepository,
      UserActivityRepository(UserActivityDataSource(provider)),
    );
    final getMacroGoal = GetMacroGoalUsecase(configRepository);

    final existed =
        await intakeRepository.getIntakeById(target.intake.id) != null;
    if (!existed) await intakeRepository.addIntake(target.intake);

    final config = await configRepository.getConfig();
    final offsetMinutes = config.dayStartOffsetTotalMinutes;
    final day = DayBoundaryCalc.logicalDayOfMinutes(
      target.intake.dateTime,
      offsetMinutes,
    );
    if (!await addTrackedDay.hasTrackedDay(day)) {
      double kcalGoal = await getKcalGoal.getKcalGoal();
      final learned = await _tryReadAdaptiveTarget(
        provider: provider,
        userRepository: userRepository,
        manualAdjustment: config.userKcalAdjustment,
      );
      if (learned != null) kcalGoal = learned;
      await addTrackedDay.addNewTrackedDay(
        day,
        kcalGoal,
        await getMacroGoal.getCarbsGoal(kcalGoal),
        await getMacroGoal.getFatsGoal(kcalGoal),
        await getMacroGoal.getProteinsGoal(kcalGoal),
      );
    }

    // Rebuild the summary from diary truth, honouring the profile's logical
    // day boundary. This is safe to repeat and repairs partial writes.
    final sameDay = (await intakeRepository.getAllIntakesDBO())
        .map(IntakeEntity.fromIntakeDBO)
        .where(
          (intake) => _sameCalendarDay(
            DayBoundaryCalc.logicalDayOfMinutes(intake.dateTime, offsetMinutes),
            day,
          ),
        );
    await trackedDayRepository.reconcileDayTracked(
      day,
      sameDay.fold(0, (sum, intake) => sum + intake.totalKcal),
      sameDay.fold(0, (sum, intake) => sum + intake.totalCarbsGram),
      sameDay.fold(0, (sum, intake) => sum + intake.totalFatsGram),
      sameDay.fold(0, (sum, intake) => sum + intake.totalProteinsGram),
    );

    return ProfileIntakeWriteResult(
      target,
      existed
          ? ProfileIntakeWriteStatus.alreadyLogged
          : ProfileIntakeWriteStatus.logged,
    );
  }

  bool _sameCalendarDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  Future<double?> _tryReadAdaptiveTarget({
    required HiveDBProvider provider,
    required UserRepository userRepository,
    required double? manualAdjustment,
  }) async {
    try {
      final raw = provider.trackingBox.get('@adaptive');
      if (raw == null || raw.isEmpty) return null;
      final s = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final at = DateTime.tryParse(s['appliedAt'] as String? ?? '');
      final target = s['target'];
      final now = DateTime.now();
      final user = await userRepository.getUserData();
      if (s['enabled'] != true ||
          at == null ||
          now.isBefore(at) ||
          now.difference(at) > const Duration(days: 14) ||
          s['goal'] != AdaptiveRepository.goalSignature(user, manualAdjustment) ||
          target is! num ||
          !target.isFinite ||
          target < 1000 ||
          target > 6000) {
        return null;
      }
      return target.toDouble();
    } on Object {
      // Scoped providers do not open TrackingBox unless running on active profile.
      return null;
    }
  }

  Future<void> copyToProfiles(
    List<IntakeEntity> intakes,
    List<ProfileEntity> targetProfiles,
  ) async {
    for (final target in targetProfiles) {
      await _copyToProfile(intakes, target);
    }
  }

  Future<void> _copyToProfile(
    List<IntakeEntity> intakes,
    ProfileEntity target,
  ) async {
    final suffix = target.boxSuffix;

    // Guard against copying into the active profile — its boxes are live
    // and open. Closing them in the finally-block would tear down the
    // app's working set. The sheet already filters the active profile out
    // today, but this keeps the usecase safe regardless of caller.
    if (target.id == _hiveDBProvider.activeProfileId) return;

    final scoped = await _openScoped(suffix);

    final userRepository = UserRepository(UserDataSource(scoped));
    // A profile that hasn't finished onboarding has no user data and no
    // goals to seed a tracked day with — skip it rather than guess. Still
    // close the boxes we just opened so this early return doesn't leak them.
    if (!await userRepository.hasUserData()) {
      await _closeScoped(suffix);
      return;
    }

    try {
      final intakeRepository = IntakeRepository(IntakeDataSource(scoped));
      final addTrackedDay = AddTrackedDayUsecase(
        TrackedDayRepository(TrackedDayDataSource(scoped)),
      );
      final configRepository = ConfigRepository(ConfigDataSource(scoped));
      final getKcalGoal = GetKcalGoalUsecase(
        userRepository,
        configRepository,
        UserActivityRepository(UserActivityDataSource(scoped)),
      );
      final getMacroGoal = GetMacroGoalUsecase(configRepository);

      for (final intake in intakes) {
        final copy = IntakeEntity(
          id: IdGenerator.getUniqueID(),
          unit: intake.unit,
          amount: intake.amount,
          type: intake.type,
          meal: intake.meal,
          dateTime: intake.dateTime,
        );
        await intakeRepository.addIntake(copy);

        final day = copy.dateTime;
        if (!await addTrackedDay.hasTrackedDay(day)) {
          final kcalGoal = await getKcalGoal.getKcalGoal();
          await addTrackedDay.addNewTrackedDay(
            day,
            kcalGoal,
            await getMacroGoal.getCarbsGoal(kcalGoal),
            await getMacroGoal.getFatsGoal(kcalGoal),
            await getMacroGoal.getProteinsGoal(kcalGoal),
          );
        }
        await addTrackedDay.addDayCaloriesTracked(day, copy.totalKcal);
        await addTrackedDay.addDayMacrosTracked(
          day,
          carbsTracked: copy.totalCarbsGram,
          fatTracked: copy.totalFatsGram,
          proteinTracked: copy.totalProteinsGram,
        );
      }
    } finally {
      // These boxes were opened solely for this copy — close them so they
      // don't stay resident (memory/file handles) for the rest of the app's
      // lifetime, mirroring how switching profiles closes the outgoing
      // box-set. The shared appConfigBox is left untouched.
      await _closeScoped(suffix);
    }
  }

  Future<ScopedHiveDBProvider> _openScoped(String suffix) async {
    try {
      return ScopedHiveDBProvider(
        intakeBox: await _hiveDBProvider.openScopedBox<IntakeDBO>(
          HiveDBProvider.intakeBoxName,
          suffix,
        ),
        trackedDayBox: await _hiveDBProvider.openScopedBox<TrackedDayDBO>(
          HiveDBProvider.trackedDayBoxName,
          suffix,
        ),
        userBox: await _hiveDBProvider.openScopedBox<UserDBO>(
          HiveDBProvider.userBoxName,
          suffix,
        ),
        configBox: await _hiveDBProvider.openScopedBox<ConfigDBO>(
          HiveDBProvider.configBoxName,
          suffix,
        ),
        userActivityBox: await _hiveDBProvider.openScopedBox<UserActivityDBO>(
          HiveDBProvider.userActivityBoxName,
          suffix,
        ),
        appConfigBox: _hiveDBProvider.appConfigBox,
      );
    } on Object {
      await _closeScoped(suffix);
      rethrow;
    }
  }

  Future<void> _closeScoped(String suffix) => Future.wait([
    _hiveDBProvider.closeScopedBox<IntakeDBO>(
      HiveDBProvider.intakeBoxName,
      suffix,
    ),
    _hiveDBProvider.closeScopedBox<TrackedDayDBO>(
      HiveDBProvider.trackedDayBoxName,
      suffix,
    ),
    _hiveDBProvider.closeScopedBox<UserDBO>(HiveDBProvider.userBoxName, suffix),
    _hiveDBProvider.closeScopedBox<ConfigDBO>(
      HiveDBProvider.configBoxName,
      suffix,
    ),
    _hiveDBProvider.closeScopedBox<UserActivityDBO>(
      HiveDBProvider.userActivityBoxName,
      suffix,
    ),
  ]);
}
