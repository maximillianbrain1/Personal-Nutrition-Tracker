import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_scaffold.dart';
import 'package:opennutritracker/core/presentation/widgets/add_item_bottom_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/demo_mode_banner.dart';
import 'package:opennutritracker/core/presentation/widgets/home_appbar.dart';
import 'package:opennutritracker/core/presentation/widgets/main_appbar.dart';
import 'package:opennutritracker/core/utils/health_rationale_service.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/features/native_surfaces/native_surfaces.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/presentation/training_page.dart';
import 'package:opennutritracker/features/training/presentation/widgets/active_workout_mini_bar.dart';
import 'package:opennutritracker/features/training/presentation/widgets/training_quick_add_sheet.dart';
import 'package:opennutritracker/features/training_sharing/training_share.dart';
import 'package:opennutritracker/features/training_sharing/training_share_screen.dart';
import 'package:opennutritracker/features/trends/presentation/trends_page.dart';
import 'package:opennutritracker/generated/l10n.dart';

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});

  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> with WidgetsBindingObserver {
  late final WellnessRepository? _wellness =
      locator.isRegistered<WellnessRepository>()
      ? locator<WellnessRepository>()
      : null;
  late final TrainingRepository? _training =
      locator.isRegistered<TrainingRepository>()
      ? locator<TrainingRepository>()
      : null;

  void _refreshHealth() {
    final repository = _wellness;
    if (repository != null) unawaited(repository.syncIfDue());
  }

  int _selectedPageIndex = 0;
  final Set<int> _visitedTabs = {0};
  StreamSubscription<Uri>? _nativeLinks;
  String? _lastLink;
  DateTime? _lastLinkAt;
  bool _isDemoData = false;
  bool _checkingHealthRationale = false;

  static const List<Widget> _allPages = [
    HomePage(),
    DiaryPage(),
    TrainingPage(),
    TrendsPage(),
    ProfilePage(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (locator.isRegistered<NativeSurfaces>()) {
      final links = AppLinks();
      _nativeLinks = links.uriLinkStream.listen(_openNativeLink);
      unawaited(
        links.getInitialLink().then((uri) {
          if (uri != null) _openNativeLink(uri);
        }),
      );
    }
    _wellness?.db.addListener(_refreshHealth);
    _refreshHealth();
    _loadConfigDrivenUi();
    _training?.load();
  }

  @override
  void dispose() {
    unawaited(_nativeLinks?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    _wellness?.db.removeListener(_refreshHealth);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      _refreshHealth();
      _maybeOpenHealthRationale();
    }
  }

  Future<void> _loadConfigDrivenUi() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    setState(() => _isDemoData = config.isDemoData);
    await _maybeOpenHealthRationale();
  }

  Future<void> _maybeOpenHealthRationale() async {
    if (_checkingHealthRationale) return;
    _checkingHealthRationale = true;
    final bool requested;
    try {
      requested = await HealthRationaleService.consumePendingRequest();
    } finally {
      _checkingHealthRationale = false;
    }
    if (!requested || !mounted) return;
    await Navigator.of(context).pushNamed(NavigationOptions.healthSyncRoute);
  }

  @override
  void didChangeDependencies() {
    if (locator.isRegistered<NativeSurfaces>()) {
      locator<NativeSurfaces>().start(S.of(context));
    }
    super.didChangeDependencies();
  }

  PreferredSizeWidget _buildAppBar(BuildContext context) {
    final s = S.of(context);
    return switch (_selectedPageIndex) {
      0 => const HomeAppbar(),
      1 => MainAppbar(title: s.diaryLabel, iconData: Icons.book),
      2 => MainAppbar(title: s.trainingTitle, iconData: Icons.fitness_center),
      3 => MainAppbar(title: s.trendsLabel, iconData: Icons.insights),
      _ => MainAppbar(title: s.youLabel, iconData: Icons.account_circle),
    };
  }

  @override
  Widget build(BuildContext context) {
    final trainingRepo = _training;
    return AdaptiveAppScaffold(
      appBar: _buildAppBar(context),
      selectedIndex: _selectedPageIndex,
      onDestinationSelected: _setPage,
      onAdd: () => _onFabPressed(context),
      addLabel: _selectedPageIndex == 2
          ? S.of(context).trainingNewWorkout
          : S.of(context).addLabel,
      destinations: [
        AppNavigationDestination(
          id: 'nav-home',
          icon: Icons.home_outlined,
          selectedIcon: Icons.home_rounded,
          label: S.of(context).homeLabel,
        ),
        AppNavigationDestination(
          id: 'nav-diary',
          icon: Icons.book_outlined,
          selectedIcon: Icons.book_rounded,
          label: S.of(context).diaryLabel,
        ),
        AppNavigationDestination(
          id: 'nav-training',
          icon: Icons.fitness_center_outlined,
          selectedIcon: Icons.fitness_center,
          label: S.of(context).trainingTitle,
        ),
        AppNavigationDestination(
          id: 'nav-trends',
          icon: Icons.insights_outlined,
          selectedIcon: Icons.insights_rounded,
          label: S.of(context).trendsLabel,
        ),
        AppNavigationDestination(
          id: 'nav-you',
          icon: Icons.account_circle_outlined,
          selectedIcon: Icons.account_circle_rounded,
          label: S.of(context).youLabel,
        ),
      ],
      body: Column(
        children: [
          if (_isDemoData) const DemoModeBanner(),
          Expanded(
            child: IndexedStack(
              index: _selectedPageIndex,
              children: [
                for (var i = 0; i < _allPages.length; i++)
                  _visitedTabs.contains(i)
                      ? _allPages[i]
                      : const SizedBox.shrink(),
              ],
            ),
          ),
          if (trainingRepo != null && _selectedPageIndex != 2)
            ActiveWorkoutMiniBar(
              repository: trainingRepo,
              onResume: (session) {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => TrainingSessionScreen(
                      sessionId: session.id,
                      repository: trainingRepo,
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }

  void _openNativeLink(Uri uri) {
    if (uri.scheme != 'breakscale') return;
    final now = DateTime.now();
    if (_lastLink == uri.toString() &&
        _lastLinkAt != null &&
        now.difference(_lastLinkAt!) < const Duration(seconds: 3)) {
      return;
    }
    _lastLink = uri.toString();
    _lastLinkAt = now;
    if (uri.host == 'share') {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        try {
          final share = TrainingShare.decode(uri.toString());
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  TrainingShareScreen(share: share, importing: true),
            ),
          );
        } on Exception {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(S.of(context).shareTrainingInvalid)),
            );
          }
        }
      });
      return;
    }
    if (uri.host != 'native' || uri.userInfo.isNotEmpty || uri.hasPort) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final section = uri.pathSegments.firstOrNull;
      if (section == 'workout') {
        final repository = locator<TrainingRepository>();
        await repository.load();
        final session = repository.sessions
            .where((s) => s.isActive)
            .firstOrNull;
        if (!mounted) return;
        if (session != null) {
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => TrainingPage(initialSessionId: session.id),
            ),
          );
          return;
        }
      }
      _setPage(['recovery', 'workouts', 'workout'].contains(section) ? 2 : 0);
    });
  }

  void _setPage(int selectedIndex) {
    setState(() {
      _selectedPageIndex = selectedIndex;
      _visitedTabs.add(selectedIndex);
    });
  }

  Future<void> _onFabPressed(BuildContext context) async {
    final trainingRepo = _training;
    if (_selectedPageIndex == 2 && trainingRepo != null) {
      await showTrainingQuickAddSheet(
        context,
        repository: trainingRepo,
        onOpenFoodSheet: () => _showFoodAddSheet(context),
      );
      return;
    }
    await _showFoodAddSheet(context);
  }

  Future<void> _showFoodAddSheet(BuildContext context) async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!context.mounted) return;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (BuildContext context) {
        return AddItemBottomSheet(
          day: DateTime.now(),
          showActivityTracking: config.showActivityTracking,
          usesImperialUnits: config.usesImperialFoodUnits,
          suggestedType: MealTypeSuggester.suggestFromTime(DateTime.now()),
        );
      },
    );
  }
}
