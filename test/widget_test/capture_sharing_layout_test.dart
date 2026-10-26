import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:opennutritracker/features/depth_capture/portion_size_screen.dart';
import 'package:opennutritracker/features/training_sharing/training_share.dart';
import 'package:opennutritracker/features/training_sharing/training_share_screen.dart';
import 'package:opennutritracker/features/training/data/training_repository.dart';
import 'package:opennutritracker/features/training/domain/training_catalog.dart';
import 'package:opennutritracker/generated/l10n.dart';
import '../helpers/fake_hive_db_provider.dart';

void main() {
  testWidgets(
    'capture and sharing remain usable at 320 points and 200 percent text',
    (tester) async {
      final semantics = tester.ensureSemantics();
      try {
        tester.view.physicalSize = const Size(320, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final db = FakeHiveDBProvider(),
            repository = TrainingRepository(FakeHiveDBProvider());
        Widget app(Widget home) => MaterialApp(
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: TextScaler.linear(2)),
            child: child!,
          ),
          home: home,
        );
        await tester.pumpWidget(app(const PortionSizeScreen()));
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.bySemanticsIdentifier('portion-apply'),
          300,
          scrollable: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        await tester.tap(find.bySemanticsIdentifier('portion-apply'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        final share = TrainingShare.routine(TrainingCatalog.routines.first);
        await tester.pumpWidget(
          app(
            TrainingShareScreen(share: share, db: db, repository: repository),
          ),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.bySemanticsIdentifier('training-share-export-card'),
          300,
          scrollable: find.byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.bySemanticsIdentifier('training-share-export-card'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        repository.dispose();
      } finally {
        semantics.dispose();
      }
    },
  );
}
