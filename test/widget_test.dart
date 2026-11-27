import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:temp_memo/constants/app_constants.dart';
import 'package:temp_memo/main.dart';
import 'package:temp_memo/services/purchase_service.dart';

void main() {
  testWidgets('TempMemoApp smoke test', (WidgetTester tester) async {
    final purchaseService = StubPurchaseService();
    addTearDown(purchaseService.dispose);

    await tester.pumpWidget(
      TempMemoApp(
        purchaseService: purchaseService,
        adsInitialization: Future<bool>.value(false),
      ),
    );

    expect(find.text(AppConstants.appTitle), findsOneWidget);
    expect(find.text('0文字'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'テスト');
    await tester.pump();

    expect(find.text('3文字'), findsOneWidget);
  });

  testWidgets('Handles extreme screen sizes and resizes without overflow', (
    WidgetTester tester,
  ) async {
    final purchaseService = StubPurchaseService();
    addTearDown(purchaseService.dispose);

    // 極狭・極低画面（Galaxy Z Flip カバー画面や横向き+キーボード想定）
    const sizes = <Size>[
      Size(240, 260),
      Size(640, 160),
      Size(0, 0),
      Size(360, 800),
    ];

    for (final size in sizes) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        TempMemoApp(
          purchaseService: purchaseService,
          adsInitialization: Future<bool>.value(false),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
    }

    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  });

  testWidgets('Handles clear + undo and lifecycle transitions safely', (
    WidgetTester tester,
  ) async {
    final purchaseService = StubPurchaseService();
    addTearDown(purchaseService.dispose);

    await tester.pumpWidget(
      TempMemoApp(
        purchaseService: purchaseService,
        adsInitialization: Future<bool>.value(false),
      ),
    );

    await tester.enterText(find.byType(TextField), 'こんにちは');
    await tester.pump();
    expect(find.text('5文字'), findsOneWidget);

    // 全消去 → Undo（SnackBar の表示アニメーション完了を待ってからタップ）
    await tester.tap(find.text(AppConstants.clearLabel));
    await tester.pumpAndSettle();
    expect(find.text('0文字'), findsOneWidget);

    await tester.tap(find.text(AppConstants.undoLabel));
    await tester.pumpAndSettle();
    expect(find.text('5文字'), findsOneWidget);

    // inactive / hidden / paused の遷移ではメモを維持
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'こんにちは',
    );

    // detached で安全にメモリクリア（detached 中はフレーム描画が停止するため controller を直接検証）
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.detached);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      isEmpty,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('Remove ads bottom sheet handles narrow height without overflow',
      (WidgetTester tester) async {
    final purchaseService = StubPurchaseService();
    addTearDown(purchaseService.dispose);

    tester.view.physicalSize = const Size(260, 280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      TempMemoApp(
        purchaseService: purchaseService,
        adsInitialization: Future<bool>.value(false),
      ),
    );

    // 高速連打しても多重オープン・例外にならないこと
    final button = find.text('広告削除');
    await tester.tap(button);
    await tester.tap(button, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(find.text(AppConstants.removeAdsTitle), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
