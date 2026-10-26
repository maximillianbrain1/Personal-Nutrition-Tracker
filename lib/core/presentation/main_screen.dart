import 'package:opennutritracker/features/training_sharing/training_share.dart';
import 'package:opennutritracker/features/training_sharing/training_share_screen.dart';
import 'package:app_links/app_links.dart';
import 'package:opennutritracker/features/native_surfaces/native_surfaces.dart';
import 'dart:async';
import 'package:opennutritracker/features/health_sync/wellness_repository.dart';
import 'package:opennutritracker/features/training/presentation/training_page.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:flutter/material.dart';
import 'package:opennutritracker/core/domain/usecase/get_config_usecase.dart';
import 'package:opennutritracker/core/presentation/widgets/add_item_bottom_sheet.dart';
import 'package:opennutritracker/core/presentation/widgets/demo_mode_banner.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_scaffold.dart';
import 'package:opennutritracker/core/utils/health_rationale_service.dart';
import 'package:opennutritracker/core/utils/locator.dart';
import 'package:opennutritracker/core/utils/meal_type_suggester.dart';
import 'package:opennutritracker/core/utils/navigation_options.dart';
import 'package:opennutritracker/features/diary/diary_page.dart';
import 'package:opennutritracker/core/presentation/widgets/home_appbar.dart';
import 'package:opennutritracker/features/home/home_page.dart';
import 'package:opennutritracker/core/presentation/widgets/main_appbar.dart';
import 'package:opennutritracker/features/profile/profile_page.dart';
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
  void _refreshHealth() {
    final repository = _wellness;
    if (repository != null) unawaited(repository.syncIfDue());
  }

  int _selectedPageIndex = 0;
  StreamSubscription<Uri>? _nativeLinks;
  String? _lastLink;
  DateTime? _lastLinkAt;
  bool _isDemoData = false;

  /// Guards against two lifecycle events asking the platform at once. The
  /// platform side clears the flag on read, so a race would not open the
  /// screen twice — but it would spend two channel round trips finding out.
  bool _checkingHealthRationale = false;

  late List<Widget> _bodyPages;
  late List<PreferredSizeWidget> _appbarPages;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (locator.isRegistered<NativeSurfaces>()) {
      final links = AppLinks();
      _nativeLinks = links.uriLinkStream.listen(_openNativeLink);
      unawaited(links.getInitialLink().then((uri) { if (uri != null) _openNativeLink(uri); }));
    }
    _wellness?.db.addListener(_refreshHealth);
    _refreshHealth();
    _loadConfigDrivenUi();
    if (locator.isRegistered<TrainingRepository>()) {
      locator<TrainingRepository>().load();
    }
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
    // The activity is singleTop, so Health Connect reaching a process that is
    // already running never rebuilds this screen — a resume is the only signal
    // that an intent arrived.
    if (state == AppLifecycleState.resumed) {
      _refreshHealth();
      _maybeOpenHealthRationale();
    }
  }

  // Checked once per screen instance rather than kept live — leaving demo mode
  // always replaces this whole screen with the onboarding route (see
  // DemoModeBanner), so there is no in-place transition to react to.
  //
  // The policy-change notice #887 specified is deliberately **not** shown for
  // revision 1. #887's reasoning stands on the record and was not refuted —
  // the corrections name recipients that were always receiving data, so users
  // were under-informed for the whole time rather than recently — but the call
  // was made not to spend a first-launch dialog on it. The mechanism itself is
  // kept, not deleted: `URLConst.policyRevision`, the seeding in
  // `OnboardingBloc.saveOnboardingData` and `PolicyChangeDialog` are all still
  // live and tested, so a future revision that does warrant telling people can
  // restore this by calling the dialog again. What is gone is one call, not
  // the ability to notify.
  Future<void> _loadConfigDrivenUi() async {
    final config = await locator<GetConfigUsecase>().getConfig();
    if (!mounted) return;
    setState(() => _isDemoData = config.isDemoData);
    await _maybeOpenHealthRationale();
  }

  /// Opens the health-sync screen when Health Connect asked the app to explain
  /// what it wants health data for (#927).
  ///
  /// Health Connect starts the app rather than rendering anything itself, so
  /// without this the user is dropped on the diary having asked a question
  /// nothing answered. The screen names the data, says what it is used for,
  /// and links the privacy policy.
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
    if (locator.isRegistered<NativeSurfaces>()) locator<NativeSurfaces>().start(S.of(context));
    _bodyPages = [
      const HomePage(),
      const DiaryPage(),
      const TrainingPage(),
      const TrendsPage(),
      const ProfilePage(),
    ];
    _appbarPages = [
      const HomeAppbar(),
      MainAppbar(title: S.of(context).diaryLabel, iconData: Icons.book),
      MainAppbar(title: S.of(context).trainingTitle, iconData: Icons.fitness_center),
      MainAppbar(title: S.of(context).trendsLabel, iconData: Icons.insights),
      MainAppbar(title: S.of(context).youLabel, iconData: Icons.account_circle),
    ];
    super.didChangeDependencies();
  }

  @override
  Widget build(BuildContext context) {
    return AdaptiveAppScaffold(
      appBar: _appbarPages[_selectedPageIndex],
      selectedIndex: _selectedPageIndex,
      onDestinationSelected: _setPage,
      onAdd: () => _onFabPressed(context),
      addLabel: S.of(context).addLabel,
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
              children: _bodyPages,
            ),
          ),
        ],
      ),
    );
  }

  void _openNativeLink(Uri uri) {
    if (uri.scheme != 'breakscale') return;
    final now = DateTime.now();
    if (_lastLink == uri.toString() && _lastLinkAt != null && now.difference(_lastLinkAt!) < const Duration(seconds: 3)) return;
    _lastLink = uri.toString(); _lastLinkAt = now;
    if (uri.host == 'share') {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (!mounted) return;
        try {
          final share = TrainingShare.decode(uri.toString());
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrainingShareScreen(share: share, importing: true)));
        } on Exception {
          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(S.of(context).shareTrainingInvalid)));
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
        final session = repository.sessions.where((s)=>s.isActive).firstOrNull;
        if (!mounted) return;
        if (session != null) {
          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TrainingPage(initialSessionId: session.id)));
          return;
        }
      }
      _setPage(['recovery','workouts','workout'].contains(section) ? 2 : 0);
    });
  }

  void _setPage(int selectedIndex) {
    setState(() {
      _selectedPageIndex = selectedIndex;
    });
  }

  Future<void> _onFabPressed(BuildContext context) async {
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
