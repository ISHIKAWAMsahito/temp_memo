import 'dart:async';

import 'package:flutter/material.dart';
import 'package:google_mobile_ads/google_mobile_ads.dart';

import '../constants/app_constants.dart';
import '../services/purchase_service.dart';

/// 上部バナー広告。
/// 広告削除済み・読み込み失敗・未読み込み・画面幅不足の間は高さ0にしてレイアウトを詰める。
/// 折りたたみ端末（Galaxy Z Flip 等）の動的リサイズや初期化遅延による例外を防止する。
class BannerAdWidget extends StatefulWidget {
  const BannerAdWidget({
    super.key,
    required this.purchaseService,
    this.adsInitialization,
  });

  final PurchaseService purchaseService;

  /// AdMob SDK の初期化完了を待つ Future。null または false 時はロードを行わない。
  final Future<bool>? adsInitialization;

  @override
  State<BannerAdWidget> createState() => _BannerAdWidgetState();
}

class _BannerAdWidgetState extends State<BannerAdWidget> {
  static const int _minAdWidthDp = 120;
  static const Duration _resizeDebounceDuration = Duration(milliseconds: 300);

  BannerAd? _ad;
  bool _loaded = false;
  bool _disposed = false;
  bool _sdkReady = false;
  int _loadToken = 0;
  int? _requestedWidth;
  Timer? _resizeDebounce;

  @override
  void initState() {
    super.initState();
    widget.purchaseService.addListener(_onPurchaseChanged);
    _awaitAdsInitialization();
  }

  @override
  void didUpdateWidget(covariant BannerAdWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.purchaseService != widget.purchaseService) {
      oldWidget.purchaseService.removeListener(_onPurchaseChanged);
      widget.purchaseService.addListener(_onPurchaseChanged);
      _onPurchaseChanged();
    }
    if (oldWidget.adsInitialization != widget.adsInitialization) {
      _sdkReady = false;
      _awaitAdsInitialization();
    }
  }

  Future<void> _awaitAdsInitialization() async {
    final initFuture = widget.adsInitialization;
    if (initFuture == null) return;
    try {
      final ok = await initFuture;
      if (_disposed || !mounted || !ok) return;
      setState(() => _sdkReady = true);
    } catch (e) {
      debugPrint('BannerAdWidget adsInitialization error: $e');
    }
  }

  void _handleInsufficientWidth() {
    if (_disposed || !mounted) return;
    _resizeDebounce?.cancel();
    _requestedWidth = null;
    if (_ad != null || _loaded) {
      _loadToken++;
      _disposeCurrentAd(notifyUi: true);
    }
  }

  void _scheduleLoadForWidth(int widthDp) {
    if (_disposed ||
        !mounted ||
        !_sdkReady ||
        widget.purchaseService.adsRemoved) {
      return;
    }
    if (widthDp < _minAdWidthDp) {
      // 画面幅が 0 以下・極狭の間は既存広告も破棄し、ロードしない
      _handleInsufficientWidth();
      return;
    }
    if (_requestedWidth == widthDp) return;
    _requestedWidth = widthDp;

    // 現在の広告が新しい幅に収まらない場合は即座に破棄し、
    // 一度アンマウントされた同一 AdView の再マウント（already has a parent クラッシュ）を防ぐ
    final currentAd = _ad;
    if (currentAd != null && currentAd.size.width > widthDp) {
      _loadToken++;
      _disposeCurrentAd(notifyUi: true);
    }

    _resizeDebounce?.cancel();
    // 初回ロード（または破棄直後）は即座に開始し、幅拡大時の再ロードはデバウンスする
    if (_ad == null && !_loaded) {
      unawaited(_loadAdForWidth(widthDp));
    } else {
      _resizeDebounce = Timer(_resizeDebounceDuration, () {
        if (!_disposed && mounted) {
          unawaited(_loadAdForWidth(widthDp));
        }
      });
    }
  }

  Future<void> _loadAdForWidth(int widthDp) async {
    if (_disposed ||
        !mounted ||
        !_sdkReady ||
        widget.purchaseService.adsRemoved ||
        widthDp < _minAdWidthDp) {
      return;
    }

    final int token = ++_loadToken;

    // 既存広告があれば先にツリーから外して破棄（PlatformView の親重複クラッシュ防止）
    _disposeCurrentAd(notifyUi: true);

    AdSize? adSize;
    try {
      adSize = await AdSize.getLargeAnchoredAdaptiveBannerAdSize(widthDp)
          .timeout(const Duration(seconds: 5));
    } catch (e) {
      debugPrint('BannerAdWidget adaptive size error: $e');
    }

    if (_disposed ||
        !mounted ||
        token != _loadToken ||
        widget.purchaseService.adsRemoved) {
      return;
    }

    // アダプティブサイズが取得できない・異常値の場合は、幅が足りる時のみ標準バナーへフォールバック
    if (adSize == null || adSize.width <= 0 || adSize.height <= 0) {
      if (widthDp >= AdSize.banner.width) {
        adSize = AdSize.banner;
      } else {
        return;
      }
    }

    // 実表示幅がコンテナ幅を超えないか再確認
    if (adSize.width > widthDp) {
      return;
    }

    final bannerAd = BannerAd(
      adUnitId: AppConstants.bannerAdUnitId, // テスト/本番は定数で切替
      size: adSize,
      request: const AdRequest(),
      listener: BannerAdListener(
        onAdLoaded: (ad) {
          if (_disposed ||
              !mounted ||
              token != _loadToken ||
              widget.purchaseService.adsRemoved ||
              ad != _ad) {
            _safeDisposeAd(ad);
            return;
          }
          setState(() => _loaded = true);
        },
        onAdFailedToLoad: (ad, error) {
          debugPrint('BannerAd failed to load: $error');
          _safeDisposeAd(ad);
          if (_disposed || !mounted || token != _loadToken) return;
          if (_ad == ad) {
            setState(() {
              _ad = null;
              _loaded = false;
            });
          }
        },
      ),
    );

    _ad = bannerAd;

    try {
      await bannerAd.load();
    } catch (e) {
      debugPrint('BannerAd load() threw: $e');
      _safeDisposeAd(bannerAd);
      if (!_disposed && mounted && token == _loadToken && _ad == bannerAd) {
        setState(() {
          _ad = null;
          _loaded = false;
        });
      }
    }
  }

  void _safeDisposeAd(Ad ad) {
    try {
      unawaited(
        ad.dispose().catchError((Object e) {
          debugPrint('BannerAd dispose error: $e');
        }),
      );
    } catch (e) {
      debugPrint('BannerAd dispose sync error: $e');
    }
  }

  void _disposeCurrentAd({bool notifyUi = false}) {
    final oldAd = _ad;
    _ad = null;
    _loaded = false;
    if (notifyUi && mounted && !_disposed) {
      setState(() {});
    }
    if (oldAd != null) {
      _safeDisposeAd(oldAd);
    }
  }

  void _onPurchaseChanged() {
    if (_disposed || !mounted) return;
    if (widget.purchaseService.adsRemoved) {
      _loadToken++;
      _resizeDebounce?.cancel();
      _requestedWidth = null;
      _disposeCurrentAd(notifyUi: true);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _loadToken++;
    _resizeDebounce?.cancel();
    widget.purchaseService.removeListener(_onPurchaseChanged);
    _disposeCurrentAd(notifyUi: false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.purchaseService.adsRemoved) {
      return const SizedBox.shrink();
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxWidth = constraints.maxWidth;
        if (!maxWidth.isFinite || maxWidth <= 0) {
          if (_ad != null || _loaded) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _handleInsufficientWidth();
            });
          }
          return const SizedBox.shrink();
        }

        final widthDp = maxWidth.truncate();
        if (_sdkReady && widthDp != _requestedWidth) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!_disposed && mounted) {
              _scheduleLoadForWidth(widthDp);
            }
          });
        }

        final ad = _ad;
        if (!_loaded || ad == null) {
          return const SizedBox.shrink();
        }

        final adWidth = ad.size.width.toDouble();
        final adHeight = ad.size.height.toDouble();
        // 画面リサイズ直後に現在の広告サイズがコンテナ幅を超過・不正値になった場合は描画を避ける
        if (adWidth <= 0 || adHeight <= 0 || adWidth > maxWidth) {
          return const SizedBox.shrink();
        }

        return Center(
          child: SizedBox(
            width: adWidth,
            height: adHeight,
            child: AdWidget(key: ValueKey<BannerAd>(ad), ad: ad),
          ),
        );
      },
    );
  }
}
