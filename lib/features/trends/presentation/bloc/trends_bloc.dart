import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:opennutritracker/core/domain/entity/body_weight_unit_entity.dart';
import 'package:opennutritracker/core/domain/entity/tracked_day_entity.dart';
import 'package:opennutritracker/core/domain/entity/weight_log_entity.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_tracked_day_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_user_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_water_intake_usecase.dart';
import 'package:opennutritracker/core/domain/usecase/get_weight_log_usecase.dart';
import 'package:opennutritracker/core/data/repository/intake_repository.dart';
import 'package:opennutritracker/features/trends/domain/entity/nutrition_analytics.dart';
import 'package:opennutritracker/features/trends/domain/service/nutrition_analytics_service.dart';

part 'trends_event.dart';
part 'trends_state.dart';

class TrendsBloc extends Bloc<TrendsEvent, TrendsState> {
  final GetTrackedDayUsecase _getTrackedDayUsecase;
  final GetWeightLogUsecase _getWeightLogUsecase;
  final GetUserUsecase _getUserUsecase;
  final GetConfigUsecase _getConfigUsecase;
  final GetWaterIntakeUsecase _getWaterIntakeUsecase;
  final IntakeRepository? _intakeRepository;
  final NutritionAnalyticsService _analyticsService;

  TrendsBloc(
    this._getTrackedDayUsecase,
    this._getWeightLogUsecase,
    this._getUserUsecase,
    this._getConfigUsecase,
    this._getWaterIntakeUsecase, {
    IntakeRepository? intakeRepository,
    NutritionAnalyticsService analyticsService =
        const NutritionAnalyticsService(),
  }) : _intakeRepository = intakeRepository,
       _analyticsService = analyticsService,
       super(const TrendsInitial()) {
    on<LoadTrendsEvent>((event, emit) async {
      emit(const TrendsLoading());
      try {
        final now = DateTime.now();
        final today = DateTime(now.year, now.month, now.day);
        final isCustom =
            event.rangeDays == -1 &&
            event.customStart != null &&
            event.customEnd != null;
        // A custom selection should normally always carry its dates. If an
        // older refresh caller only preserves the -1 sentinel, fall back to
        // the standard 30-day range instead of constructing a negative
        // duration.
        final selectedRangeDays = event.rangeDays == -1 && !isCustom
            ? 30
            : event.rangeDays;
        final selectedEnd = isCustom
            ? DateTime(
                event.customEnd!.year,
                event.customEnd!.month,
                event.customEnd!.day,
              )
            : today;
        // rangeDays 0 is the "All" chip: pull a wide window and let the actual
        // span fall out of the earliest data point below.
        final isAll = selectedRangeDays == 0;
        final fetchDays = isAll
            ? 3650
            : isCustom
            ? selectedEnd
                      .difference(
                        DateTime(
                          event.customStart!.year,
                          event.customStart!.month,
                          event.customStart!.day,
                        ),
                      )
                      .inDays +
                  1
            : selectedRangeDays;
        final selectedStart = isCustom
            ? DateTime(
                event.customStart!.year,
                event.customStart!.month,
                event.customStart!.day,
              )
            : selectedEnd.subtract(Duration(days: fetchDays - 1));
        final endOfSelection = DateTime(
          selectedEnd.year,
          selectedEnd.month,
          selectedEnd.day,
          23,
          59,
          59,
        );
        final days = await _getTrackedDayUsecase.getTrackedDaysByRange(
          selectedStart,
          endOfSelection,
        );
        // The full weight history; the chart windows it for display. This
        // mirrors the weight-history screen, so a reading from weeks ago
        // still shows once the range is wide enough to include it.
        final weight = await _getWeightLogUsecase.getAllEntries();
        weight.sort((a, b) => a.date.compareTo(b.date));
        // The 7 days before this week, for a week-over-week consistency delta.
        final priorWeek = await _getTrackedDayUsecase.getTrackedDaysByRange(
          selectedEnd.subtract(const Duration(days: 13)),
          DateTime(
            selectedEnd.year,
            selectedEnd.month,
            selectedEnd.day - 7,
            23,
            59,
            59,
          ),
        );
        final user = await _getUserUsecase.getUserData();
        final config = await _getConfigUsecase.getConfig();

        // Water totalled per calendar day; the card fills missing days with 0.
        final waterEntries = await _getWaterIntakeUsecase.getAllEntries();
        final waterByDay = <DateTime, int>{};
        for (final e in waterEntries) {
          final d = DateTime(e.dateTime.year, e.dateTime.month, e.dateTime.day);
          waterByDay[d] = (waterByDay[d] ?? 0) + e.amountMl;
        }

        // For a fixed chip the window is the chip; for "All" it stretches back
        // to exactly the earliest data point (across days, weight, and water)
        // so the charts begin at the first entry rather than padding empty
        // days in front of it. A 2-day floor keeps a single entry renderable.
        int windowDays;
        if (isCustom) {
          windowDays = fetchDays;
        } else if (!isAll) {
          windowDays = selectedRangeDays;
        } else {
          DateTime? earliest;
          void consider(DateTime d) {
            if (earliest == null || d.isBefore(earliest!)) earliest = d;
          }

          for (final d in days) {
            consider(DateTime(d.day.year, d.day.month, d.day.day));
          }
          for (final w in weight) {
            consider(DateTime(w.date.year, w.date.month, w.date.day));
          }
          for (final k in waterByDay.keys) {
            consider(k);
          }
          windowDays = earliest == null
              ? 30 // no data yet: a sensible empty-chart width
              : (selectedEnd.difference(earliest!).inDays + 1).clamp(2, 3650);
        }

        final period = NutritionPeriod(
          isCustom
              ? selectedStart
              : selectedEnd.subtract(Duration(days: windowDays - 1)),
          selectedEnd,
        );
        NutritionAnalyticsReport? analytics;
        if (_intakeRepository != null) {
          final previous = period.previous;
          final previousDays = await _getTrackedDayUsecase
              .getTrackedDaysByRange(
                previous.start,
                DateTime(
                  previous.end.year,
                  previous.end.month,
                  previous.end.day,
                  23,
                  59,
                  59,
                ),
              );
          final intakes = await _intakeRepository.getIntakesByLogicalDayRange(
            previous.start,
            period.end,
            dayStartOffsetMinutes: config.dayStartOffsetTotalMinutes,
          );
          analytics = _analyticsService.analyze(
            period: period,
            trackedDays: days,
            previousTrackedDays: previousDays,
            intakes: intakes,
            weightEntries: weight,
            dayStartOffsetMinutes: config.dayStartOffsetTotalMinutes,
          );
        }

        emit(
          TrendsLoaded(
            rangeDays: selectedRangeDays,
            windowDays: windowDays,
            days: days,
            priorWeek: priorWeek,
            weight: weight,
            bodyWeightUnit: config.bodyWeightUnit,
            targetWeightKg: user.targetWeightKg,
            waterByDay: waterByDay,
            waterGoalMl: config.effectiveDailyWaterGoalMl(
              user.gender,
              caloriesProfile: user.caloriesProfile,
            ),
            periodStart: period.start,
            periodEnd: period.end,
            analytics: analytics,
          ),
        );
      } catch (e) {
        emit(TrendsFailed(e.toString()));
      }
    });
  }
}
