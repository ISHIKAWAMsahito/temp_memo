import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:temp_memo/constants/app_constants.dart';
import 'package:temp_memo/main.dart';
import 'package:temp_memo/services/purchase_service.dart';
import 'package:temp_memo/services/settings_service.dart';
import 'package:temp_memo/widgets/banner_ad_widget.dart';

void main() {
  testWidgets('TempMemoApp smoke test, colors, and Japanese localization', (
    WidgetTester tester,
  ) async {
    final purchaseService = StubPurchaseService();
    final settingsService = InMemorySettingsService();
    addTearDown(purchaseService.dispose);
    addTearDown(settingsService.dispose);

    await tester.pumpWidget(
      TempMemoApp(
        purchaseService: purchaseService,
        settingsService: settingsService,
        adsInitialization: Future<bool>.value(false),
      ),
    );

    expect(find.text(AppConstants.appTitle), findsOneWidget);
    expect(find.text('0文字'), findsOneWidget);

    // 日本語ローカライズが適用されていること（テキスト選択メニュー等の表記）
    final textFieldContext = tester.element(find.byType(TextField));
    final localizations = MaterialLocalizations.of(textFieldContext);
    expect(localizations.copyButtonLabel, 'コピー');
    expect(localizations.pasteButtonLabel, '貼り付け');
    expect(localizations.cutButtonLabel, '切り取り');
    expect(localizations.selectAllButtonLabel, 'すべてを選択');

    // ColorScheme による背景差別化（Scaffold 背景とメモ入力枠）が設定されていること
    final scheme = Theme.of(textFieldContext).colorScheme;
    final scaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(scaffold.backgroundColor, scheme.surfaceContainerLow);

    final editorBoxFinder = find.ancestor(
      of: find.byType(TextField),
      matching: find.byType(DecoratedBox),
    );
    final editorBox = tester.widget<DecoratedBox>(editorBoxFinder.first);
    final decoration = editorBox.decoration as BoxDecoration;
    expect(decoration.color, scheme.surfaceContainerLowest);
    expect(decoration.borderRadius, BorderRadius.circular(12));
    expect(
      decoration.border,
      Border.all(color: scheme.outlineVariant, width: 1),
    );

    // バナー広告は画面最下部ではなく、SafeArea 内の最上部に配置されていること
    expect(scaffold.bottomNavigationBar, isNull);
    expect(scaffold.body, isA<SafeArea>());

    final bodySafeAreaFinder = find.byWidget(scaffold.body!);
    final bannerFinder = find.descendant(
      of: bodySafeAreaFinder,
      matching: find.byType(BannerAdWidget),
    );
    expect(bannerFinder, findsOneWidget);

    final bodyColumn = tester.widget<Column>(
      find.ancestor(of: bannerFinder, matching: find.byType(Column)).first,
    );
    expect(bodyColumn.children.first, isA<BannerAdWidget>());

    final safeAreaTop = tester.getTopLeft(bodySafeAreaFinder).dy;
    final bannerRect = tester.getRect(bannerFinder);
    final textFieldRect = tester.getRect(find.byType(TextField));
    final actionBarRect = tester.getRect(find.text('0文字'));

    // 余計な上部余白がなく、未表示時は高さ0でメモ入力欄や操作バーより上にあること
    expect(bannerRect.top, safeAreaTop);
    expect(bannerRect.height, 0);
    expect(bannerRect.bottom, lessThanOrEqualTo(textFieldRect.top));
    expect(bannerRect.bottom, lessThanOrEqualTo(actionBarRect.top));

    await tester.enterText(find.byType(TextField), 'テスト');
    await tester.pump();

    expect(find.text('3文字'), findsOneWidget);
  });

  testWidgets('Handles extreme screen sizes and resizes without overflow', (
    WidgetTester tester,
  ) async {
    final purchaseService = StubPurchaseService();
    final settingsService = InMemorySettingsService(
      initialFontSize: MemoFontSize.extraLarge,
    );
    addTearDown(purchaseService.dispose);
    addTearDown(settingsService.dispose);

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
          settingsService: settingsService,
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

  testWidgets(
      'Handles clear confirmation dialog, undo, and lifecycle transitions safely',
      (WidgetTester tester) async {
    final purchaseService = StubPurchaseService();
    final settingsService = InMemorySettingsService();
    addTearDown(purchaseService.dispose);
    addTearDown(settingsService.dispose);

    await tester.pumpWidget(
      TempMemoApp(
        purchaseService: purchaseService,
        settingsService: settingsService,
        adsInitialization: Future<bool>.value(false),
      ),
    );

    await tester.enterText(find.byType(TextField), 'こんにちは');
    await tester.pump();
    expect(find.text('5文字'), findsOneWidget);

    // 全消去タップ → 確認ダイアログ表示 → キャンセルで消去されないこと
    await tester.tap(find.text(AppConstants.clearLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text(AppConstants.clearConfirmTitle), findsOneWidget);
    expect(find.text(AppConstants.clearConfirmMessage), findsOneWidget);

    await tester.tap(find.text(AppConstants.cancelLabel));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('5文字'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'こんにちは',
    );
    expect(find.text(AppConstants.clearLabel), findsOneWidget);
    expect(find.text(AppConstants.undoLabel), findsNothing);

    // 全消去タップ → 「消去する」タップで消去され、「元に戻す」へ切り替わること
    await tester.tap(find.text(AppConstants.clearLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppConstants.confirmClearLabel));
    await tester.pumpAndSettle();
    expect(find.text('0文字'), findsOneWidget);
    expect(find.text(AppConstants.undoLabel), findsOneWidget);
    expect(find.text(AppConstants.clearLabel), findsNothing);

    // 「元に戻す」で復元＆「全消去」へ戻ること
    await tester.tap(find.text(AppConstants.undoLabel));
    await tester.pump();
    expect(find.text('5文字'), findsOneWidget);
    expect(find.text(AppConstants.clearLabel), findsOneWidget);
    expect(find.text(AppConstants.undoLabel), findsNothing);

    // 全消去後に1文字以上新しく入力すると「元に戻す」を破棄して即「全消去」へ戻り、再度全消去・復元できること
    await tester.tap(find.text(AppConstants.clearLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppConstants.confirmClearLabel));
    await tester.pumpAndSettle();
    expect(find.text(AppConstants.undoLabel), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'あ');
    await tester.pump();
    expect(find.text('1文字'), findsOneWidget);
    expect(find.text(AppConstants.clearLabel), findsOneWidget);
    expect(find.text(AppConstants.undoLabel), findsNothing);

    // 新しい入力を再度全消去して元に戻すと、古いテキストではなく新しいテキストが復元されること
    await tester.tap(find.text(AppConstants.clearLabel));
    await tester.pumpAndSettle();
    await tester.tap(find.text(AppConstants.confirmClearLabel));
    await tester.pumpAndSettle();
    expect(find.text(AppConstants.undoLabel), findsOneWidget);

    await tester.tap(find.text(AppConstants.undoLabel));
    await tester.pump();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'あ',
    );

    // 再度入力してライフサイクル検証
    await tester.enterText(find.byType(TextField), 'こんにちは');
    await tester.pump();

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

  testWidgets(
      'Changes font size via AppBar menu and persists setting across restarts',
      (WidgetTester tester) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});

    final purchaseService1 = StubPurchaseService();
    final settingsService1 = SharedPreferencesSettingsService();
    addTearDown(purchaseService1.dispose);
    addTearDown(settingsService1.dispose);
    await settingsService1.initialize();

    await tester.pumpWidget(
      TempMemoApp(
        purchaseService: purchaseService1,
        settingsService: settingsService1,
        adsInitialization: Future<bool>.value(false),
      ),
    );
    await tester.pump();

    // 初期値は「標準」(16.0)
    var textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.style?.fontSize, MemoFontSize.standard.fontSize);
    expect(
      textField.decoration?.hintStyle?.fontSize,
      MemoFontSize.standard.fontSize,
    );

    // AppBar の文字サイズメニューから「大」(20.0) を選択
    await tester.tap(find.byIcon(Icons.format_size));
    await tester.pumpAndSettle();

    final standardItem = tester.widget<CheckedPopupMenuItem<MemoFontSize>>(
      find.ancestor(
        of: find.text(MemoFontSize.standard.label),
        matching: find.byType(CheckedPopupMenuItem<MemoFontSize>),
      ),
    );
    expect(standardItem.checked, isTrue);

    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<MemoFontSize>,
        MemoFontSize.large.label,
      ),
    );
    await tester.pumpAndSettle();

    textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.style?.fontSize, MemoFontSize.large.fontSize);
    expect(
      textField.decoration?.hintStyle?.fontSize,
      MemoFontSize.large.fontSize,
    );

    // 続けて「特大」(24.0) を選択し、メモも入力しておく
    await tester.enterText(find.byType(TextField), '保存されないメモ');
    await tester.pump();

    await tester.tap(find.byIcon(Icons.format_size));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<MemoFontSize>,
        MemoFontSize.extraLarge.label,
      ),
    );
    await tester.pumpAndSettle();

    textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.style?.fontSize, MemoFontSize.extraLarge.fontSize);
    expect(
      textField.decoration?.hintStyle?.fontSize,
      MemoFontSize.extraLarge.fontSize,
    );

    // アプリ再起動相当: 新しい SettingsService を初期化し、新しい TempMemoApp を構築
    final purchaseService2 = StubPurchaseService();
    final settingsService2 = SharedPreferencesSettingsService();
    addTearDown(purchaseService2.dispose);
    addTearDown(settingsService2.dispose);
    await settingsService2.initialize();

    await tester.pumpWidget(
      TempMemoApp(
        key: const ValueKey<String>('restarted_app'),
        purchaseService: purchaseService2,
        settingsService: settingsService2,
        adsInitialization: Future<bool>.value(false),
      ),
    );
    await tester.pump();

    // 文字サイズ設定は「特大」(24.0) が保持され、メモ本文は空であること
    textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.style?.fontSize, MemoFontSize.extraLarge.fontSize);
    expect(textField.controller?.text, isEmpty);

    // 「標準」(16.0) に戻せることも確認
    await tester.tap(find.byIcon(Icons.format_size));
    await tester.pumpAndSettle();
    final extraLargeItem = tester.widget<CheckedPopupMenuItem<MemoFontSize>>(
      find.ancestor(
        of: find.text(MemoFontSize.extraLarge.label),
        matching: find.byType(CheckedPopupMenuItem<MemoFontSize>),
      ),
    );
    expect(extraLargeItem.checked, isTrue);

    await tester.tap(
      find.widgetWithText(
        CheckedPopupMenuItem<MemoFontSize>,
        MemoFontSize.standard.label,
      ),
    );
    await tester.pumpAndSettle();

    textField = tester.widget<TextField>(find.byType(TextField));
    expect(textField.style?.fontSize, MemoFontSize.standard.fontSize);
  });

  testWidgets('Remove ads bottom sheet handles narrow height without overflow',
      (WidgetTester tester) async {
    final purchaseService = StubPurchaseService();
    final settingsService = InMemorySettingsService();
    addTearDown(purchaseService.dispose);
    addTearDown(settingsService.dispose);

    tester.view.physicalSize = const Size(260, 280);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      TempMemoApp(
        purchaseService: purchaseService,
        settingsService: settingsService,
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

  testWidgets(
      'Dismisses keyboard via tap outside and keyboard-hide button when keyboard is visible',
      (WidgetTester tester) async {
    final purchaseService = StubPurchaseService();
    final settingsService = InMemorySettingsService();
    addTearDown(purchaseService.dispose);
    addTearDown(settingsService.dispose);
    addTearDown(tester.view.resetViewInsets);

    await tester.pumpWidget(
      TempMemoApp(
        purchaseService: purchaseService,
        settingsService: settingsService,
        adsInitialization: Future<bool>.value(false),
      ),
    );
    await tester.pump();

    final focusNode =
        tester.widget<TextField>(find.byType(TextField)).focusNode!;
    // 起動直後は autofocus で入力状態
    expect(focusNode.hasFocus, isTrue);

    // キーボード非表示時は閉じるアイコンボタンが表示されないこと
    expect(find.byIcon(Icons.keyboard_hide_outlined), findsNothing);

    // 入力欄以外（AppBar 領域や下部文字数ラベル）タップでフォーカスが外れること
    await tester.tap(find.text(AppConstants.appTitle));
    await tester.pump();
    expect(focusNode.hasFocus, isFalse);

    // 再度入力欄をタップしてフォーカスを当て、キーボード表示中をシミュレート
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);

    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pump();

    // キーボード表示中のみアイコンボタンが表示され、タップでキーボードを閉じられること
    final hideButton = find.byIcon(Icons.keyboard_hide_outlined);
    expect(hideButton, findsOneWidget);

    await tester.tap(hideButton);
    await tester.pump();
    expect(focusNode.hasFocus, isFalse);

    // 下部バーの文字数領域タップでも閉じられること
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(focusNode.hasFocus, isTrue);

    await tester.tap(find.text('0文字'));
    await tester.pump();
    expect(focusNode.hasFocus, isFalse);

    // キーボードが閉じたらアイコンボタンも非表示に戻ること
    tester.view.viewInsets = FakeViewPadding.zero;
    await tester.pump();
    expect(find.byIcon(Icons.keyboard_hide_outlined), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
