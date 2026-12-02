import 'dart:async';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import 'constants/app_constants.dart';
import 'screens/memo_screen.dart';
import 'services/purchase_service.dart';
import 'services/settings_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 未捕捉のフレームワーク例外・非同期例外によるプロセス即死を防止
  FlutterError.onError = (FlutterErrorDetails details) {
    FlutterError.presentError(details);
    debugPrint('FlutterError: ${details.exceptionAsString()}');
  };
  PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
    debugPrint('Uncaught platform error: $error\n$stack');
    return true;
  };

  // 課金・設定サービス生成（コンストラクタではネイティブチャネルを叩かない設計）
  final purchaseService = PurchaseService.create();
  final settingsService = SettingsService.create();

  // AdMob初期化・課金初期化・設定読み込みは runApp() をブロックさせずに非同期実行する
  // （Play自動テスト・未ログイン端末・独自OSでの起動時ANR/タイムアウト防止）
  final adsInitialization = _initializeMobileAdsSafely();
  unawaited(purchaseService.initialize());
  unawaited(settingsService.initialize());

  runApp(
    TempMemoApp(
      purchaseService: purchaseService,
      settingsService: settingsService,
      adsInitialization: adsInitialization,
    ),
  );
}

Future<bool> _initializeMobileAdsSafely() async {
  try {
    await MobileAds.instance.initialize().timeout(const Duration(seconds: 10));
    return true;
  } catch (e) {
    debugPrint('AdMob initialize error: $e');
    return false;
  }
}

class TempMemoApp extends StatelessWidget {
  const TempMemoApp({
    super.key,
    required this.purchaseService,
    required this.settingsService,
    this.adsInitialization,
  });

  final PurchaseService purchaseService;
  final SettingsService settingsService;

  /// AdMob SDK の初期化完了を通知する Future。
  /// テスト環境など未指定時は広告ロードを行わない。
  final Future<bool>? adsInitialization;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      // 「終了で消去する」仕様と OS の savedInstanceState 復元（および長文時の
      // TransactionTooLargeException）が競合しないよう restorationScopeId は設定しない
      title: AppConstants.appTitle,
      debugShowCheckedModeBanner: false,
      locale: const Locale('ja', 'JP'),
      supportedLocales: const [Locale('ja', 'JP')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      themeMode: ThemeMode.system, // 端末設定に追従
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.light,
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.teal,
        brightness: Brightness.dark,
      ),
      home: MemoScreen(
        purchaseService: purchaseService,
        settingsService: settingsService,
        adsInitialization: adsInitialization,
      ),
    );
  }
}
