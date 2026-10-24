import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/widgets/adaptive_app_scaffold.dart';

const _destinations = [
  AppNavigationDestination(
    id: 'nav-home',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home,
    label: 'Home',
  ),
  AppNavigationDestination(
    id: 'nav-diary',
    icon: Icons.book_outlined,
    selectedIcon: Icons.book,
    label: 'Diary',
  ),
  AppNavigationDestination(
    id: 'nav-trends',
    icon: Icons.insights_outlined,
    selectedIcon: Icons.insights,
    label: 'Trends',
  ),
  AppNavigationDestination(
    id: 'nav-you',
    icon: Icons.person_outline,
    selectedIcon: Icons.person,
    label: 'You',
  ),
];

class _Harness extends StatefulWidget {
  const _Harness();
  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> {
  int selected = 0;
  @override
  Widget build(BuildContext context) => AdaptiveAppScaffold(
    appBar: AppBar(title: const Text('Tracker')),
    body: IndexedStack(
      index: selected,
      children: const [
        Center(child: Text('Home content')),
        _Draft(),
        Center(child: Text('Trends content')),
        Center(child: Text('Profile content')),
      ],
    ),
    destinations: _destinations,
    selectedIndex: selected,
    onDestinationSelected: (index) => setState(() => selected = index),
    onAdd: () {},
    addLabel: 'Add',
  );
}

class _Draft extends StatefulWidget {
  const _Draft();
  @override
  State<_Draft> createState() => _DraftState();
}

class _DraftState extends State<_Draft> {
  final controller = TextEditingController();
  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      TextField(controller: controller),
      for (var i = 0; i < 50; i++) SizedBox(height: 60, child: Text('Meal $i')),
    ],
  );
}

void main() {
  testWidgets(
    'folding preserves the selected tab, draft, and scroll position',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) => AppWindowInsets(child: child!),
          home: const _Harness(),
        ),
      );
      await tester.tap(find.text('Diary'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '125');
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.drag(find.byType(ListView), const Offset(0, -350));
      await tester.pumpAndSettle();
      final state = tester.state<_DraftState>(find.byType(_Draft));
      final scroll = tester.state<ScrollableState>(find.byType(Scrollable));
      final offset = scroll.position.pixels;
      for (final size in const [
        Size(850, 740),
        Size(1100, 380),
        Size(390, 800),
      ]) {
        tester.view.physicalSize = size;
        await tester.pumpAndSettle();
        expect(tester.state(find.byType(_Draft)), same(state));
        expect(state.controller.text, '125');
        expect(scroll.position.pixels, offset);
        expect(
          tester
              .widget<AdaptiveAppScaffold>(find.byType(AdaptiveAppScaffold))
              .selectedIndex,
          1,
        );
        expect(
          find.byType(NavigationRail),
          size.width >= 720 ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
      await tester.tap(find.text('You'));
      await tester.pumpAndSettle();
      expect(find.text('Profile content').hitTestable(), findsOneWidget);
    },
  );

  testWidgets('asymmetric safe areas update around screens and modal routes', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(850, 740);
    tester.view.padding = const FakeViewPadding(
      left: 56,
      right: 18,
      bottom: 24,
    );
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) => AppWindowInsets(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showDialog<void>(
                context: context,
                builder: (_) => const Dialog(
                  child: SizedBox(height: 100, child: Text('Dialog')),
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    expect(tester.getRect(find.byType(Scaffold)).left, 56);
    expect(tester.getRect(find.byType(Scaffold)).right, 832);
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Dialog)).left, greaterThanOrEqualTo(56));
    expect(tester.getRect(find.byType(Dialog)).right, lessThanOrEqualTo(832));
    tester.view.padding = const FakeViewPadding(
      left: 18,
      right: 56,
      bottom: 24,
    );
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byType(Scaffold)).left, 18);
    expect(tester.getRect(find.byType(Scaffold)).right, 794);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'readable content caps width without making a sheet fill height',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            bottomSheet: ReadableContent(
              maxWidth: 600,
              child: SizedBox(height: 140),
            ),
          ),
        ),
      );
      expect(tester.getSize(find.byType(ReadableContent)).height, 140);
      expect(tester.getSize(find.byType(SizedBox).last).width, 600);
    },
  );
}
