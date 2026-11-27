# 一時メモ（temp_memo）セットアップと提出前チェック

## セットアップ
1. `flutter create --platforms=android --org com.example temp_memo` を実行
2. 生成されたフォルダの `lib/` と `pubspec.yaml` を、この zip の内容で上書き
3. `android_snippets/AndroidManifest.xml` を参考に、
   `android/app/src/main/AndroidManifest.xml` へ AdMob の APPLICATION_ID を追記
4. `flutter pub get` → `flutter run`（デフォルトはテスト広告 + スタブ課金）

## ビルド切替
- 開発: `flutter run`（テスト広告 + スタブ課金）
- 本番: `flutter build appbundle --dart-define=USE_TEST_ADS=false --dart-define=USE_STUB_PURCHASE=false`

## 審査提出前の最小チェック
- [ ] AndroidManifest.xml の `com.google.android.gms.ads.APPLICATION_ID` を本番IDに変更（`~` 区切りのアプリID）
- [ ] `app_constants.dart` の `prodBannerAdUnitId` を本番バナーID（`/` 区切り）に変更
- [ ] 本番ビルドは `USE_TEST_ADS=false` `USE_STUB_PURCHASE=false` を指定したか
- [ ] Play Console に管理対象商品 `remove_ads`（買い切り）を作成し「有効」にした
- [ ] 課金テストはライセンステスター登録 + 内部テストトラック経由の実機で確認
- [ ] `android/app/build.gradle` の `minSdk` が 23 以上（google_mobile_ads の要件）
- [ ] `applicationId`（パッケージ名）を一意の値に変更
- [ ] 署名鍵（upload keystore）を作成し `key.properties` 設定、AAB を署名
- [ ] アプリ名・アイコン・スクリーンショット・ストア説明に「保存されない仕様」を明記
- [ ] Play Console の「広告を含む」申告・データセーフティ・プライバシーポリシーURLを設定
- [ ] 広告を含む場合の対象年齢/ファミリーポリシー設定を確認
- [ ] 初回起動、キーボード表示/非表示、他アプリ往復、ダークモードを実機で確認
