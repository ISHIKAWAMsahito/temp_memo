import 'package:flutter/foundation.dart';

/// アプリ全体で使う定数
class AppConstants {
  AppConstants._();

  // ---- ビルド切替 ----
  // リリースビルド時はデフォルト false（--dart-define で上書き可能）
  static const bool useTestAds =
      bool.fromEnvironment('USE_TEST_ADS', defaultValue: !kReleaseMode);

  // リリースビルド時はデフォルト false（--dart-define で上書き可能）
  // true の間は課金をスタブ（疑似購入）で動かす
  static const bool useStubPurchase =
      bool.fromEnvironment('USE_STUB_PURCHASE', defaultValue: !kReleaseMode);

  // ---- AdMob ----
  // Google公式のテスト用バナーID（Android）
  static const String testBannerAdUnitId =
      'ca-app-pub-3940256099942544/6300978111';
  // クローズドテスト用: Google公式のテスト用バナーID（本番公開時に本番IDへ差し替え）
  static const String prodBannerAdUnitId =
      'ca-app-pub-3940256099942544/6300978111';

  static String get bannerAdUnitId =>
      useTestAds ? testBannerAdUnitId : prodBannerAdUnitId;

  // ---- アプリ内課金 ----
  // Play Console で登録する「管理対象商品（買い切り）」のID
  static const String removeAdsProductId = 'remove_ads';

  // ---- 文言 ----
  static const String appTitle = '一時メモ';
  static const String noticeText = '※このメモは保存されません。アプリを終了すると消去されます';
  static const String clearLabel = '全消去';
  static const String copyLabel = 'コピー';
  static const String copiedMessage = 'コピーしました';
  static const String clearedMessage = 'メモを消去しました';
  static const String undoLabel = '元に戻す';
  static const String hideKeyboardTooltip = 'キーボードを閉じる';
  static const String fontSizeTooltip = '文字サイズ';
  static const String clearConfirmTitle = 'メモを全消去';
  static const String clearConfirmMessage = '入力中のメモをすべて消去しますか？';
  static const String cancelLabel = 'キャンセル';
  static const String confirmClearLabel = '消去する';
  static const String removeAdsTitle = '広告を削除';
}
