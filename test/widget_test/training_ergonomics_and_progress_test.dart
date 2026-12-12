import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/domain/entity/user_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_gender_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_pal_entity.dart';
import 'package:opennutritracker/core/domain/entity/user_weight_goal_entity.dart';
import 'package:opennutritracker/core/styles/app_palette.dart';
import 'package:opennutritracker/core/styles/app_theme.dart';
import 'package:opennutritracker/core/utils/hive_db_provider.dart';
import 'package:opennutritracker/features/body_tracking/tracking_repository.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/features/training/domain/training_models.dart';
import 'package:opennutritracker/features/training/presentation/training_page.dart';
import 'package:opennutritracker/features/training/presentation/widgets/training_progress_dashboard.dart';
import 'package:opennutritracker/features/training/presentation/widgets/training_quick_add_sheet.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _InMemoryTrainingRepository extends TrainingRepository {
  final List<TrainingSession> _items;
  final List<TrainingRoutine> _customRoutines;

  _InMemoryTrainingRepository({
    List<TrainingSession> sessions = const [],
    List<TrainingRoutine> routines = const [],
  }) : _items = List.of(sessions),
       _customRoutines = List.of(routines),
       super(HiveDBProvider());

  @override
  bool get isLoaded => true;

  @override
  Future<void> ensureLoaded() async {}

  @override
  List<TrainingSession> get sessions => List.unmodifiable(_items);

  @override
  List<TrainingRoutine> get routines => List.unmodifiable(_customRoutines);

  @override
  Future<void> saveSession(TrainingSession session) async {
    final hasOtherActive = _items.any(
      (s) =>
          s.id != session.id &&
          (s.status == TrainingSessionStatus.inProgress ||
              s.status == TrainingSessionStatus.paused),
    );
    if (hasOtherActive &&
        (session.status == TrainingSessionStatus.inProgress ||
            session.status == TrainingSessionStatus.paused)) {
      throw StateError('Finish or cancel the active workout first');
    }
    _items.removeWhere((s) => s.id == session.id);
    _items.add(session);
    notifyListeners();
  }
}

class _FakeTrackingRepository extends TrackingRepository {
  final List<TrackingRecord> _records;
  _FakeTrackingRepository(this._records) : super(HiveDBProvider());

  @override
  List<TrackingRecord> get records => _records;
}

Widget _app(Widget home) => MaterialApp(
  theme: buildAppTheme(AppPalette.light),
  locale: const Locale('en'),
  localizationsDelegates: const [
    S.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: const [Locale('en')],
  home: home,
);

void main() {
  testWidgets(
    'can finish current workout and start a new workout directly inside TrainingSessionScreen without going back',
    (tester) async {
      final initial = TrainingSession(
        id: 'active-1',
        name: 'Morning Push',
        startedAt: DateTime(2026, 12, 11, 10),
        status: TrainingSessionStatus.inProgress,
        exercises: [
          SessionExercise(
            id: 'ex-1',
            exercise: TrainingCatalog.exercises.first,
            sets: [
              TrainingSet(
                id: 'set-1',
                loadKg: 60,
                reps: 8,
                status: TrainingSetStatus.completed,
              ),
            ],
          ),
        ],
      );
      final repo = _InMemoryTrainingRepository(sessions: [initial]);
      addTearDown(repo.dispose);

      tester.view.physicalSize = const Size(700, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _app(TrainingSessionScreen(sessionId: 'active-1', repository: repo)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Morning Push'), findsOneWidget);

      // Tap "+ New" directly inside the workout screen AppBar.
      await tester.tap(
        find.bySemanticsIdentifier('training-session-new-workout'),
      );
      await tester.pumpAndSettle();

      // Choose "Start empty workout" in the quick-add sheet.
      await tester.tap(
        find.bySemanticsIdentifier('training-quick-empty-workout'),
      );
      await tester.pumpAndSettle();

      // Confirm "Finish current & start new".
      await tester.tap(find.bySemanticsIdentifier('training-switch-finish'));
      await tester.pumpAndSettle();

      expect(repo.sessions, hasLength(2));
      final oldSession = repo.sessions.firstWhere((s) => s.id == 'active-1');
      final newSession = repo.sessions.firstWhere((s) => s.id != 'active-1');
      expect(oldSession.status, TrainingSessionStatus.completed);
      expect(newSession.status, TrainingSessionStatus.inProgress);

      // Screen replaced in-place with the new empty workout logbook!
      expect(
        find.bySemanticsIdentifier('training-empty-add-exercise'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'TrainingQuickAddSheet exposes food escape hatch when launched from Training tab FAB',
    (tester) async {
      final repo = _InMemoryTrainingRepository();
      addTearDown(repo.dispose);
      var openedFoodSheet = false;

      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Scaffold(
              body: TrainingQuickAddSheet(
                hostContext: context,
                repository: repo,
                onOpenFoodSheet: () => openedFoodSheet = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.bySemanticsIdentifier('training-quick-open-food'));
      await tester.pumpAndSettle();

      expect(openedFoodSheet, isTrue);
    },
  );

  testWidgets(
    'TrainingProgressDashboard renders body map, body health calculations, workload ratios, and formula sheets',
    (tester) async {
      final now = DateTime.utc(2026, 12, 11, 16);
      final bench = TrainingCatalog.exerciseById('bench-press')!;
      final session = TrainingSession(
        id: 'done-1',
        name: 'Heavy Bench Day',
        startedAt: now.subtract(const Duration(hours: 3)),
        endedAt: now.subtract(const Duration(hours: 2)),
        status: TrainingSessionStatus.completed,
        exercises: [
          SessionExercise(
            id: 'se-1',
            exercise: bench,
            sets: [
              TrainingSet(
                id: 'st-1',
                status: TrainingSetStatus.completed,
                loadKg: 80,
                reps: 5,
                repsInReserve: 2,
                completedAt: now.subtract(const Duration(hours: 2)),
              ),
            ],
          ),
        ],
      );
      final repo = _InMemoryTrainingRepository(sessions: [session]);
      final tracking = _FakeTrackingRepository([
        TrackingRecord(
          id: 'm1',
          kind: 'measurement',
          name: 'waist',
          unit: 'cm',
          value: 82,
          date: now,
        ),
        TrackingRecord(
          id: 'm2',
          kind: 'measurement',
          name: 'bodyFat',
          unit: '%',
          value: 16,
          date: now,
        ),
      ]);
      addTearDown(repo.dispose);
      addTearDown(tracking.dispose);

      final user = UserEntity(
        birthday: DateTime(1996, 1, 1),
        heightCM: 180,
        weightKG: 80,
        gender: UserGenderEntity.male,
        goal: UserWeightGoalEntity.maintainWeight,
        pal: UserPALEntity.active,
      );

      tester.view.physicalSize = const Size(700, 2200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _app(
          Scaffold(
            body: TrainingProgressDashboard(
              repository: repo,
              onOpenSession: (_) {},
              injectedUser: user,
              injectedTracking: tracking,
              now: now,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Body health metrics, workload breakdown, and multi-1RM records render.
      expect(find.textContaining('0.46'), findsOneWidget); // WHtR 82/180
      expect(find.textContaining('Heavy Bench Day'), findsOneWidget);
      expect(find.textContaining('Brzycki'), findsOneWidget);

      // Open body health formulas sheet.
      await tester.tap(
        find.bySemanticsIdentifier('progress-body-formulas-btn'),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('BMR (Mifflin-St Jeor 1990)'), findsOneWidget);
      expect(find.textContaining('Careau et al. 2021'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
