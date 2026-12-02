import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// メモ本文の文字サイズ設定（3段階）
enum MemoFontSize {
  standard('標準', 16.0, 1.5),
  large('大', 20.0, 1.5),
  extraLarge('特大', 24.0, 1.45);

  const MemoFontSize(this.label, this.fontSize, this.lineHeight);

  final String label;
  final double fontSize;
  final double lineHeight;

  /// 永続化文字列から安全に復元（不明値・null は標準にフォールバック）
  static MemoFontSize fromName(String? name) {
    for (final value in MemoFontSize.values) {
      if (value.name == name) {
        return value;
      }
    }
    return MemoFontSize.standard;
  }
}

/// 表示設定の共通インターフェース。
/// UI はこの型だけに依存し、テストではインメモリ実装やモック差し替えが可能。
/// 永続化するのは表示設定のみで、メモ本文は一切保存しない。
abstract class SettingsService extends ChangeNotifier {
  MemoFontSize get fontSize;

  Future<void> initialize();
  Future<void> setFontSize(MemoFontSize size);

  static SettingsService create() => SharedPreferencesSettingsService();
}

/// テスト・プレビュー用のインメモリ実装
class InMemorySettingsService extends SettingsService {
  InMemorySettingsService({
    MemoFontSize initialFontSize = MemoFontSize.standard,
  }) : _fontSize = initialFontSize;

  MemoFontSize _fontSize;
  bool _disposed = false;

  @override
  MemoFontSize get fontSize => _fontSize;

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  Future<void> initialize() async {}

  @override
  Future<void> setFontSize(MemoFontSize size) async {
    if (_disposed || _fontSize == size) return;
    _fontSize = size;
    _safeNotifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

/// 実機向け: SharedPreferences を用いた設定永続化実装
class SharedPreferencesSettingsService extends SettingsService {
  SharedPreferencesSettingsService({
    Future<SharedPreferences> Function()? preferencesLoader,
  }) : _preferencesLoader = preferencesLoader ?? SharedPreferences.getInstance;

  static const String fontSizeStorageKey = 'memo_font_size';
  static const Duration _prefsTimeout = Duration(seconds: 5);

  final Future<SharedPreferences> Function() _preferencesLoader;

  SharedPreferences? _prefs;
  Future<void>? _initFuture;
  MemoFontSize _fontSize = MemoFontSize.standard;
  bool _hasUserUpdatedFontSize = false;
  bool _disposed = false;

  @override
  MemoFontSize get fontSize => _fontSize;

  void _safeNotifyListeners() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<SharedPreferences?> _getPrefsSafely() async {
    if (_prefs != null) return _prefs;
    try {
      _prefs = await _preferencesLoader().timeout(_prefsTimeout);
      return _prefs;
    } catch (e) {
      debugPrint('SettingsService SharedPreferences load error: $e');
      return null;
    }
  }

  @override
  Future<void> initialize() {
    if (_disposed) return Future<void>.value();
    return _initFuture ??= _initializeInternal().whenComplete(() {
      _initFuture = null;
    });
  }

  Future<void> _initializeInternal() async {
    final prefs = await _getPrefsSafely();
    if (_disposed || prefs == null) return;

    try {
      final stored = prefs.getString(fontSizeStorageKey);
      final loaded = MemoFontSize.fromName(stored);
      // 初期化完了前にユーザーが設定変更していた場合は最新操作を優先する
      if (!_disposed && !_hasUserUpdatedFontSize && loaded != _fontSize) {
        _fontSize = loaded;
        _safeNotifyListeners();
      }
    } catch (e) {
      debugPrint('SettingsService initialize read error: $e');
    }
  }

  @override
  Future<void> setFontSize(MemoFontSize size) async {
    if (_disposed) return;

    _hasUserUpdatedFontSize = true;
    if (_fontSize != size) {
      _fontSize = size;
      _safeNotifyListeners();
    }

    final prefs = await _getPrefsSafely();
    if (_disposed || prefs == null) return;

    try {
      await prefs
          .setString(fontSizeStorageKey, size.name)
          .timeout(_prefsTimeout);
    } catch (e) {
      debugPrint('SettingsService setFontSize save error: $e');
    }
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
