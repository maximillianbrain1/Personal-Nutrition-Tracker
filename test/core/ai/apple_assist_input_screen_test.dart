import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/core/ai/apple_assist_input_screen.dart';
import 'package:opennutritracker/core/ai/apple_intelligence_service.dart';
import 'package:opennutritracker/generated/l10n.dart';

class _AvailableApple extends AppleIntelligenceService {
  @override
  Future<bool> isEnabled() async => true;
  @override
  Future<AppleIntelligenceAvailability> availability() async =>
      AppleIntelligenceAvailability.available;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  tearDown(() {
    messenger.setMockMethodCallHandler(AppleIntelligenceService.channel, null);
  });
  Widget screen({void Function(Map<String, dynamic>)? validate}) => MaterialApp(
    localizationsDelegates: const [S.delegate],
    supportedLocales: S.supportedLocales,
    home: AppleAssistInputScreen(
      service: _AvailableApple(),
      task: 'workout',
      title: 'Workout',
      validate: validate,
    ),
  );
  testWidgets('invalid drafts retain editable input and show a retry message', (
    tester,
  ) async {
    messenger.setMockMethodCallHandler(AppleIntelligenceService.channel, (
      call,
    ) async {
      if (call.method == 'availability') return 'available';
      if (call.method == 'generate') return {'exercises': []};
      return null;
    });
    await tester.pumpWidget(
      screen(
        validate: (_) {
          throw const FormatException('Invalid');
        },
      ),
    );
    await tester.enterText(
      find.byType(TextField),
      'Bench press without weight units',
    );
    await tester.tap(find.text('Prepare draft'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not prepare a draft'), findsOneWidget);
    expect(find.text('Bench press without weight units'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isTrue);
  });
  testWidgets('cancel ignores late replies and preserves the description', (
    tester,
  ) async {
    final response = Completer<Object?>();
    var cancelled = false;
    messenger.setMockMethodCallHandler(AppleIntelligenceService.channel, (
      call,
    ) async {
      if (call.method == 'availability') return 'available';
      if (call.method == 'generate') return response.future;
      if (call.method == 'cancel') cancelled = true;
      return null;
    });
    await tester.pumpWidget(screen());
    await tester.enterText(find.byType(TextField), 'Three sets of eight');
    await tester.tap(find.text('Prepare draft'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('CANCEL'));
    await tester.pump();
    response.complete({'exercises': []});
    await tester.pumpAndSettle();
    expect(cancelled, isTrue);
    expect(find.text('Three sets of eight'), findsOneWidget);
    expect(find.text('Prepare draft'), findsOneWidget);
  });
}
