import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/presentation/scanner_orientation_mixin.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _Scanner extends StatefulWidget {
  const _Scanner();
  @override
  State<_Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<_Scanner>
    with ScannerOrientationMixin<_Scanner> {
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(actions: [buildPortraitLockAction(context)]),
    body: Text(isPortraitLocked ? 'locked' : 'free'),
  );
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('$platform scanner follows resize and explicit lock choice', (
      tester,
    ) async {
      final orientations = <List<dynamic>>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'SystemChrome.setPreferredOrientations') {
            orientations.add(call.arguments as List<dynamic>);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 800);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(platform: platform),
          localizationsDelegates: const [S.delegate],
          supportedLocales: S.supportedLocales,
          home: const _Scanner(),
        ),
      );
      final defaultLocked = platform == TargetPlatform.android;
      expect(find.text(defaultLocked ? 'locked' : 'free'), findsOneWidget);
      expect(orientations.last.length, defaultLocked ? 1 : 4);
      tester.view.physicalSize = const Size(850, 740);
      await tester.pumpAndSettle();
      expect(find.text('free'), findsOneWidget);
      await tester.tap(find.byType(IconButton));
      await tester.pumpAndSettle();
      expect(find.text('locked'), findsOneWidget);
      tester.view.physicalSize = const Size(390, 800);
      await tester.pumpAndSettle();
      expect(find.text('locked'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(orientations.last.length, 4);
    });
  }
}
