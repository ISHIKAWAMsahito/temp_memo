import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:in_app_purchase/in_app_purchase.dart';

import '../constants/app_constants.dart';

/// 広告削除課金の共通インターフェース。
/// UIはこの型だけに依存するので、実装を差し替えるだけで済む。
abstract class PurchaseService extends ChangeNotifier {
  /// 広告削除済みか
  bool get adsRemoved;

  /// 購入・復元処理中か
  bool get busy;

  /// ユーザーに見せるメッセージ（エラー等）
  String? get message;

  /// 価格表示（例: ¥300）。取得前は null
  String? get priceLabel;

  Future<void> initialize();
  Future<void> buyRemoveAds();
  Future<void> restore();

  /// 設定に応じて実装を選んで生成する
  static PurchaseService create() => AppConstants.useStubPurchase
      ? StubPurchaseService()
      : PlayPurchaseService();
}

/// 開発用スタブ（メモリ上だけで購入状態を保持）
class StubPurchaseService extends PurchaseService {
  bool _adsRemoved = false;
  bool _busy = false;
  bool _disposed = false;
  String? _message;

  @override
  bool get adsRemoved => _adsRemoved;
  @override
  bool get busy => _busy;
  @override
  String? get message => _message;
  @override
  String? get priceLabel => '¥300（スタブ）';

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> buyRemoveAds() async {
    if (_busy || _disposed) return;
    _busy = true;
    _message = null;
    _safeNotifyListeners();
    await Future<void>.delayed(const Duration(seconds: 1)); // 疑似待ち
    if (_disposed) return;
    _adsRemoved = true;
    _busy = false;
    _safeNotifyListeners();
  }

  @override
  Future<void> restore() async {
    if (_busy || _disposed) return;
    _busy = true;
    _message = null;
    _safeNotifyListeners();
    await Future<void>.delayed(const Duration(milliseconds: 500));
    if (_disposed) return;
    _message = _adsRemoved ? '購入を復元しました' : '復元できる購入がありません（スタブ）';
    _busy = false;
    _safeNotifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 実機向け: in_app_purchase を使った実装
class PlayPurchaseService extends PurchaseService {
  static const Duration _iapTimeout = Duration(seconds: 10);

  InAppPurchase? _iap;
  StreamSubscription<List<PurchaseDetails>>? _subscription;
  Future<void>? _initFuture;

  bool _available = false;
  bool _adsRemoved = false;
  bool _busy = false;
  bool _disposed = false;
  String? _message;
  ProductDetails? _product;

  @override
  bool get adsRemoved => _adsRemoved;
  @override
  bool get busy => _busy;
  @override
  String? get message => _message;
  @override
  String? get priceLabel => _product?.price;

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// コンストラクタ時点では BillingClient を起動せず、利用時に安全に取得する
  InAppPurchase? _getIapSafely() {
    if (_iap != null) return _iap;
    try {
      _iap = InAppPurchase.instance;
      return _iap;
    } catch (e) {
      debugPrint('IAP instance error: $e');
      return null;
    }
  }

  @override
  Future<void> initialize() {
    if (_disposed) return Future<void>.value();
    // 初期化の二重実行を防止
    return _initFuture ??= _initializeInternal().whenComplete(() {
      _initFuture = null;
    });
  }

  Future<void> _initializeInternal() async {
    final iap = _getIapSafely();
    if (iap == null || _disposed) {
      _available = false;
      return;
    }

    try {
      _available = await iap.isAvailable().timeout(_iapTimeout);
      if (_disposed || !_available) return;

      // 購入ストリームを先に購読してから復元・商品取得を行う（二重購読を防止）
      _subscription ??= iap.purchaseStream.listen(
        _onPurchaseUpdates,
        onError: (Object e) {
          debugPrint('IAP purchaseStream error: $e');
          if (_disposed) return;
          _message = '購入処理でエラーが発生しました';
          _busy = false;
          _safeNotifyListeners();
        },
      );
    } catch (e) {
      debugPrint('IAP initialize error: $e');
      _available = false;
      return;
    }

    try {
      final response = await iap
          .queryProductDetails({AppConstants.removeAdsProductId})
          .timeout(_iapTimeout);
      if (_disposed) return;
      if (response.error != null) {
        debugPrint('IAP queryProductDetails response error: ${response.error}');
      }
      if (response.productDetails.isNotEmpty) {
        _product = response.productDetails.first;
      }
    } catch (e) {
      debugPrint('IAP queryProductDetails error: $e');
    }

    try {
      // 起動時に購入履歴を静かに復元（再インストール・端末変更対策）
      // 未ログイン端末やPlay自動テスト環境での例外・ハングは安全に吸収する
      await iap.restorePurchases().timeout(_iapTimeout);
    } catch (e) {
      debugPrint('IAP restorePurchases error: $e');
    }

    _safeNotifyListeners();
  }

  Future<void> _onPurchaseUpdates(List<PurchaseDetails> list) async {
    if (_disposed) return;
    final iap = _getIapSafely();

    try {
      for (final p in list) {
        if (_disposed) return;

        // Android プラグインはキャンセル・エラー時に productID が空のイベントを送ることがあるため、
        // 空 ID の error/canceled でも busy を確実に解除する
        final isTargetProduct = p.productID == AppConstants.removeAdsProductId;
        if (!isTargetProduct) {
          if (p.productID.isEmpty) {
            if (p.status == PurchaseStatus.error) {
              _message = '購入に失敗しました';
              _busy = false;
            } else if (p.status == PurchaseStatus.canceled) {
              _busy = false;
            }
          }
          continue;
        }

        switch (p.status) {
          case PurchaseStatus.pending:
            _busy = true;
            break;
          case PurchaseStatus.purchased:
          case PurchaseStatus.restored:
            // TODO: 本番ではサーバー側でレシート検証を推奨
            _adsRemoved = true;
            _message = null;
            _busy = false;
            break;
          case PurchaseStatus.error:
            _message = '購入に失敗しました';
            _busy = false;
            break;
          case PurchaseStatus.canceled:
            _busy = false;
            break;
        }

        if (p.status != PurchaseStatus.pending &&
            p.pendingCompletePurchase &&
            iap != null) {
          try {
            await iap.completePurchase(p).timeout(_iapTimeout);
          } catch (e) {
            debugPrint('IAP completePurchase error: $e');
          }
        }
      }
    } catch (e) {
      debugPrint('IAP _onPurchaseUpdates unexpected error: $e');
      _busy = false;
    }

    _safeNotifyListeners();
  }

  @override
  Future<void> buyRemoveAds() async {
    if (_busy || _disposed) return;

    final iap = _getIapSafely();
    if (!_available || _product == null) {
      await initialize();
      if (_disposed) return;
    }

    final product = _product;
    if (iap == null || !_available || product == null) {
      _message = '現在購入できません。時間をおいて再度お試しください';
      _safeNotifyListeners();
      return;
    }

    _busy = true;
    _message = null;
    _safeNotifyListeners();

    try {
      // 買い切り（非消費型）
      final started = await iap
          .buyNonConsumable(
            purchaseParam: PurchaseParam(productDetails: product),
          )
          .timeout(_iapTimeout);
      if (_disposed) return;
      if (!started) {
        _message = '購入を開始できませんでした';
        _busy = false;
        _safeNotifyListeners();
      }
    } catch (e) {
      debugPrint('IAP buyRemoveAds error: $e');
      if (_disposed) return;
      _message = '購入を開始できませんでした';
      _busy = false;
      _safeNotifyListeners();
    }
  }

  @override
  Future<void> restore() async {
    if (_busy || _disposed) return;

    _busy = true;
    _message = null;
    _safeNotifyListeners();

    if (!_available) {
      await initialize();
      if (_disposed) return;
      if (!_available) {
        _message = '現在復元できません';
        _busy = false;
        _safeNotifyListeners();
        return;
      }
    }

    final iap = _getIapSafely();
    if (iap == null) {
      _message = '現在復元できません';
      _busy = false;
      _safeNotifyListeners();
      return;
    }

    try {
      await iap.restorePurchases().timeout(_iapTimeout);
    } catch (e) {
      debugPrint('IAP restore error: $e');
      if (_disposed) return;
      _message = '復元に失敗しました';
    }
    if (_disposed) return;
    // 結果は purchaseStream 経由で届く。履歴が無い場合に備えて busy を解除
    _busy = false;
    _safeNotifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    final sub = _subscription;
    _subscription = null;
    if (sub != null) {
      unawaited(
        sub.cancel().catchError((Object e) {
          debugPrint('IAP subscription cancel error: $e');
        }),
      );
    }
    super.dispose();
  }
}
