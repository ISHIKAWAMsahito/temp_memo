import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../constants/app_constants.dart';
import '../services/purchase_service.dart';
import '../services/settings_service.dart';
import '../widgets/banner_ad_widget.dart';

/// 1画面完結のメモ画面。
/// テキストは永続化（DB・ストレージ・savedInstanceState 保存）を一切せず、
/// メモリ上にのみ保持し、アプリ終了時に消去される。
class MemoScreen extends StatefulWidget {
  const MemoScreen({
    super.key,
    required this.purchaseService,
    required this.settingsService,
    this.adsInitialization,
  });

  final PurchaseService purchaseService;
  final SettingsService settingsService;
  final Future<bool>? adsInitialization;

  @override
  State<MemoScreen> createState() => _MemoScreenState();
}

class _MemoScreenState extends State<MemoScreen> with WidgetsBindingObserver {
  static const double _minBodyHeight = 240.0;

  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  bool _isDisposed = false;
  bool _isSheetOpen = false;
  bool _isClearDialogOpen = false;
  String? _undoText;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!mounted || _isDisposed) return;

    // inactive / paused は通知・オーバーレイ・課金ダイアログ・他アプリ往復で連続発火するため
    // メモを消去せず、アプリ終了（detached）時のみ安全にメモリ上のテキストを消去する。
    if (state == AppLifecycleState.detached) {
      try {
        if (_controller.text.isNotEmpty) {
          _controller.clear();
        }
        _undoText = null;
        _focusNode.unfocus();
      } catch (e) {
        debugPrint('MemoScreen detached cleanup error: $e');
      }
    }
  }

  @override
  void dispose() {
    _isDisposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _focusNode.dispose();
    _controller.dispose();
    super.dispose();
  }

  /// 全消去の確認ダイアログを表示し、承認された場合のみ消去する
  Future<void> _confirmAndClear() async {
    if (!mounted || _isDisposed || _isClearDialogOpen) return;
    if (_controller.text.isEmpty) return;
    _isClearDialogOpen = true;

    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          title: const Text(AppConstants.clearConfirmTitle),
          content: const Text(AppConstants.clearConfirmMessage),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text(AppConstants.cancelLabel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text(AppConstants.confirmClearLabel),
            ),
          ],
        ),
      );
    } catch (e) {
      debugPrint('showDialog clear confirm error: $e');
    } finally {
      _isClearDialogOpen = false;
    }

    if (confirmed == true && mounted && !_isDisposed) {
      _clear();
    }
  }

  /// 全消去（直前のテキストを一時保持し、ボタンを「元に戻す」へ切替）
  void _clear() {
    if (!mounted || _isDisposed) return;
    final backup = _controller.text;
    if (backup.isEmpty) return;

    ScaffoldMessenger.maybeOf(context)?.hideCurrentSnackBar();
    setState(() {
      _undoText = backup;
    });
    _controller.clear();
    if (_focusNode.canRequestFocus) {
      _focusNode.requestFocus();
    }
  }

  /// 全消去の取り消し（一時保持したテキストを復元し、ボタンを「全消去」へ戻す）
  void _undo() {
    if (!mounted || _isDisposed) return;
    final backup = _undoText;
    if (backup == null) return;

    setState(() {
      _undoText = null;
    });
    _controller.value = TextEditingValue(
      text: backup,
      selection: TextSelection.collapsed(offset: backup.length),
    );
    if (_focusNode.canRequestFocus) {
      _focusNode.requestFocus();
    }
  }

  /// 「元に戻す」表示中に1文字以上新しく入力されたら復元用テキストを破棄して「全消去」へ戻す
  void _onTextChanged(String text) {
    if (_undoText != null && text.isNotEmpty) {
      setState(() {
        _undoText = null;
      });
    }
  }

  /// ソフトキーボードを閉じる
  void _dismissKeyboard() {
    FocusManager.instance.primaryFocus?.unfocus();
  }

  /// 全文コピー
  Future<void> _copy() async {
    if (!mounted || _isDisposed) return;
    final text = _controller.text;
    if (text.isEmpty) return;

    try {
      await Clipboard.setData(ClipboardData(text: text));
    } catch (e) {
      debugPrint('Clipboard.setData error: $e');
      if (!mounted || _isDisposed) return;
      ScaffoldMessenger.maybeOf(context)
        ?..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(
            content: Text('コピーに失敗しました'),
            duration: Duration(seconds: 2),
          ),
        );
      return;
    }

    if (!mounted || _isDisposed) return;
    ScaffoldMessenger.maybeOf(context)
      ?..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(AppConstants.copiedMessage),
          duration: Duration(seconds: 2),
        ),
      );
  }

  /// 広告削除のボトムシート
  Future<void> _showRemoveAdsSheet() async {
    if (!mounted || _isDisposed || _isSheetOpen) return;
    _isSheetOpen = true;
    _focusNode.unfocus();

    try {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheetContext) {
          final service = widget.purchaseService;
          return SafeArea(
            child: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: service,
                builder: (context, _) {
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          AppConstants.removeAdsTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          service.adsRemoved
                              ? '広告は削除済みです。ありがとうございます！'
                              : '買い切りで広告を非表示にします（一度の購入で永続）。',
                        ),
                        const SizedBox(height: 16),
                        if (!service.adsRemoved)
                          FilledButton(
                            onPressed:
                                service.busy ? null : service.buyRemoveAds,
                            child: Text(
                              service.priceLabel == null
                                  ? '購入する'
                                  : '購入する（${service.priceLabel}）',
                            ),
                          ),
                        const SizedBox(height: 8),
                        OutlinedButton(
                          onPressed: service.busy ? null : service.restore,
                          child: const Text('購入を復元'),
                        ),
                        if (service.busy) ...[
                          const SizedBox(height: 12),
                          const Center(child: CircularProgressIndicator()),
                        ],
                        if (service.message != null) ...[
                          const SizedBox(height: 12),
                          Text(
                            service.message!,
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ],
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        },
      );
    } catch (e) {
      debugPrint('showModalBottomSheet error: $e');
    } finally {
      _isSheetOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isKeyboardVisible = MediaQuery.viewInsetsOf(context).bottom > 0;

    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: _dismissKeyboard,
      child: Scaffold(
        backgroundColor: scheme.surfaceContainerLow,
        resizeToAvoidBottomInset: true, // キーボード表示時にレイアウトを縮める
        appBar: AppBar(
          backgroundColor: scheme.surfaceContainerLow,
          surfaceTintColor: Colors.transparent,
          title: const Text(
            AppConstants.appTitle,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            // 文字サイズ変更メニュー（標準 / 大 / 特大）
            ListenableBuilder(
              listenable: widget.settingsService,
              builder: (context, _) {
                final currentSize = widget.settingsService.fontSize;
                return PopupMenuButton<MemoFontSize>(
                  tooltip: AppConstants.fontSizeTooltip,
                  icon: const Icon(Icons.format_size),
                  initialValue: currentSize,
                  onSelected: (size) {
                    unawaited(widget.settingsService.setFontSize(size));
                  },
                  itemBuilder: (context) => MemoFontSize.values
                      .map(
                        (size) => CheckedPopupMenuItem<MemoFontSize>(
                          value: size,
                          checked: size == currentSize,
                          child: Text(size.label),
                        ),
                      )
                      .toList(),
                );
              },
            ),
            // 控えめな広告削除の導線
            ListenableBuilder(
              listenable: widget.purchaseService,
              builder: (context, _) => TextButton(
                onPressed: _showRemoveAdsSheet,
                child: Text(
                  widget.purchaseService.adsRemoved ? '広告削除済み' : '広告削除',
                ),
              ),
            ),
          ],
        ),
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final maxHeight = constraints.maxHeight;
              final maxWidth = constraints.maxWidth;
              if (!maxWidth.isFinite ||
                  !maxHeight.isFinite ||
                  maxWidth <= 0 ||
                  maxHeight <= 0) {
                return const SizedBox.shrink();
              }

              // 極端なアスペクト比（折りたたみカバー画面・横向き+キーボード等）でも
              // オーバーフローや TextField 高さ0例外を防ぎつつ、通常時は画面いっぱいに広げる
              final effectiveHeight = math.max(maxHeight, _minBodyHeight);
              final needsOuterScroll = maxHeight < _minBodyHeight;

              return SingleChildScrollView(
                physics: needsOuterScroll
                    ? const ClampingScrollPhysics()
                    : const NeverScrollableScrollPhysics(),
                child: SizedBox(
                  width: maxWidth,
                  height: effectiveHeight,
                  child: Column(
                    children: [
                      // 上部バナー（標準サイズ: 320x50dp、非表示時は高さ0）
                      BannerAdWidget(
                        purchaseService: widget.purchaseService,
                        adsInitialization: widget.adsInitialization,
                      ),

                      // 審査対策: 意図された仕様の明示（ラベル）
                      Container(
                        width: double.infinity,
                        color: scheme.surfaceContainerHighest,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 6,
                        ),
                        child: Text(
                          AppConstants.noticeText,
                          style: Theme.of(context).textTheme.bodySmall,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),

                      // エディタ（残り領域いっぱい。長文はスクロール）
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLowest,
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(
                                color: scheme.outlineVariant,
                                width: 1,
                              ),
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(11),
                              child: ListenableBuilder(
                                listenable: widget.settingsService,
                                builder: (context, _) {
                                  final selectedSize =
                                      widget.settingsService.fontSize;
                                  final baseStyle =
                                      Theme.of(context).textTheme.bodyLarge;
                                  final editorStyle = (baseStyle ??
                                          const TextStyle())
                                      .copyWith(
                                        fontSize: selectedSize.fontSize,
                                        height: selectedSize.lineHeight,
                                      );
                                  return TextField(
                                    controller: _controller,
                                    focusNode: _focusNode,
                                    autofocus: true, // 起動即入力
                                    expands: true,
                                    maxLines: null,
                                    minLines: null,
                                    keyboardType: TextInputType.multiline,
                                    textAlignVertical: TextAlignVertical.top,
                                    style: editorStyle,
                                    onChanged: _onTextChanged,
                                    decoration: InputDecoration(
                                      border: InputBorder.none,
                                      contentPadding: const EdgeInsets.all(16),
                                      hintText:
                                          AppConstants.noticeText, // プレースホルダーにも明記
                                      hintStyle: editorStyle.copyWith(
                                        color: scheme.onSurfaceVariant,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),
                          ),
                        ),
                      ),

                      // 下部バー: 文字数 / 全消去(または元に戻す) / コピー（極狭画面・大フォントでも折り返しでオーバーフロー防止）
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: _controller,
                        builder: (context, value, _) {
                          final isEmpty = value.text.isEmpty;
                          final canUndo = _undoText != null;
                          // 絵文字等も1文字として数える
                          final count = value.text.characters.length;
                          return Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
                            child: SizedBox(
                              width: double.infinity,
                              child: Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  Text(
                                    '$count文字',
                                    style:
                                        Theme.of(context).textTheme.bodySmall,
                                  ),
                                  Wrap(
                                    spacing: 4,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (canUndo)
                                        TextButton.icon(
                                          onPressed: _undo,
                                          icon: const Icon(Icons.undo),
                                          label: const Text(
                                            AppConstants.undoLabel,
                                          ),
                                        )
                                      else
                                        TextButton.icon(
                                          onPressed:
                                              isEmpty ? null : _confirmAndClear,
                                          icon:
                                              const Icon(Icons.delete_outline),
                                          label: const Text(
                                            AppConstants.clearLabel,
                                          ),
                                        ),
                                      FilledButton.tonalIcon(
                                        onPressed: isEmpty ? null : _copy,
                                        icon: const Icon(Icons.copy),
                                        label:
                                            const Text(AppConstants.copyLabel),
                                      ),
                                      if (isKeyboardVisible)
                                        IconButton(
                                          onPressed: _dismissKeyboard,
                                          tooltip:
                                              AppConstants.hideKeyboardTooltip,
                                          icon: const Icon(
                                            Icons.keyboard_hide_outlined,
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
