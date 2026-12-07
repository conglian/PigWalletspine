import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';

/// 展示 POP 图片。点击图片返回 `true`，其他关闭方式返回 `false`。
Future<bool> showPSFortuneOfferDialog(
  BuildContext context, {
  required Uint8List imageBytes,
  required String title,
  VoidCallback? onImpression,
}) async {
  final accepted = await showDialog<bool>(
    context: context,
    builder: (context) => _FortuneOfferDialog(
      imageBytes: imageBytes,
      title: title,
      onImpression: onImpression,
    ),
  );
  return accepted ?? false;
}

class _FortuneOfferDialog extends StatefulWidget {
  const _FortuneOfferDialog({
    required this.imageBytes,
    required this.title,
    required this.onImpression,
  });

  final Uint8List imageBytes;
  final String title;
  final VoidCallback? onImpression;

  @override
  State<_FortuneOfferDialog> createState() => _FortuneOfferDialogState();
}

class _FortuneOfferDialogState extends State<_FortuneOfferDialog>
    with WidgetsBindingObserver {
  // 本地倒计时只控制关闭按钮的出现，图片始终可点击。
  static const _closeDelaySeconds = 5;

  late final Timer _countdown;
  int _secondsLeft = _closeDelaySeconds;
  bool _finished = false;
  final _artwork = GlobalKey();
  ModalRoute<dynamic>? _route;
  Size? _imageSize;
  bool _impressionScheduled = false;
  bool _impressionReported = false;

  @override
  void initState() {
    super.initState();
    if (widget.onImpression != null) WidgetsBinding.instance.addObserver(this);
    _countdown = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = math.max(0, _closeDelaySeconds - timer.tick);
      if (remaining == 0) timer.cancel();
      setState(() => _secondsLeft = remaining);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.onImpression == null) return;
    final route = ModalRoute.of(context);
    if (!identical(route, _route)) {
      _route?.animation?.removeListener(_scheduleImpression);
      _route?.secondaryAnimation?.removeListener(_scheduleImpression);
      _route = route;
      _route?.animation?.addListener(_scheduleImpression);
      _route?.secondaryAnimation?.addListener(_scheduleImpression);
    }
    _scheduleImpression();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _scheduleImpression();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _route?.animation?.removeListener(_scheduleImpression);
    _route?.secondaryAnimation?.removeListener(_scheduleImpression);
    _countdown.cancel();
    super.dispose();
  }

  void _scheduleImpression() {
    if (widget.onImpression == null ||
        _imageSize == null ||
        _impressionScheduled ||
        _impressionReported) {
      return;
    }
    _impressionScheduled = true;
    final binding = WidgetsBinding.instance;
    binding.addPostFrameCallback((_) {
      _impressionScheduled = false;
      if (!mounted ||
          _finished ||
          _route?.isCurrent != true ||
          (_route?.animation?.value ?? 1) <= 0 ||
          (_route?.secondaryAnimation?.isDismissed ?? true) == false ||
          binding.lifecycleState != AppLifecycleState.resumed) {
        return;
      }
      final artwork = _artwork.currentContext?.findRenderObject();
      if (artwork is! RenderBox ||
          !artwork.attached ||
          !artwork.hasSize ||
          artwork.size.isEmpty) {
        return;
      }
      _impressionReported = true;
      widget.onImpression?.call();
    });
    binding.ensureVisualUpdate();
  }

  Widget _buildImageFrame(BuildContext _, Widget artwork, int? frame, bool _) {
    if (_imageSize != null) return artwork;
    final pixels = artwork is RawImage ? artwork.image : null;
    if (frame != null && pixels != null) {
      // 复用 Image.memory 已解码的首帧，让图片和弹窗使用同一宽高比。
      final size = Size(pixels.width.toDouble(), pixels.height.toDouble());
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _imageSize != null) return;
        setState(() => _imageSize = size);
        _scheduleImpression();
      });
    }
    return const SizedBox.shrink();
  }

  void _finish(bool accepted) {
    if (!mounted || _finished) return;
    final route = ModalRoute.of(context);
    final navigator = route?.navigator;
    if (route == null || navigator == null || !route.isActive) return;

    _finished = true;
    _countdown.cancel();
    if (route.isCurrent) {
      navigator.pop(accepted);
    } else {
      navigator.removeRoute(route, accepted);
    }
  }

  @override
  Widget build(BuildContext context) {
    const horizontalInset = 16.0;
    final preferredHeight = MediaQuery.sizeOf(context).height * 0.75;
    final offerLabel = widget.title.trim().isEmpty
        ? MaterialLocalizations.of(context).okButtonLabel
        : widget.title;

    return Stack(
      fit: StackFit.expand,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: () => _finish(false),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: horizontalInset,
            vertical: 8,
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final bounds = Size(
                constraints.maxWidth,
                math.min(preferredHeight, constraints.maxHeight),
              );
              final imageSize = _imageSize;
              final size = imageSize == null
                  ? bounds
                  : applyBoxFit(BoxFit.contain, imageSize, bounds).destination;
              return Center(
                child: SizedBox.fromSize(
                  size: size,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Material(
                        type: MaterialType.transparency,
                        child: Semantics(
                          button: true,
                          label: offerLabel,
                          child: InkWell(
                            onTap: imageSize == null
                                ? null
                                : () => _finish(true),
                            child: Image.memory(
                              widget.imageBytes,
                              key: _artwork,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                              frameBuilder: _buildImageFrame,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        top: 8,
                        left: 8,
                        right: 8,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            if (_secondsLeft > 0)
                              Flexible(
                                child: IgnorePointer(
                                  child: Material(
                                    color: Colors.black54,
                                    borderRadius: BorderRadius.circular(16),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      child: Text(
                                        '${_secondsLeft}s',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            else
                              CloseButton(
                                style: IconButton.styleFrom(
                                  backgroundColor: Colors.black54,
                                  foregroundColor: Colors.white,
                                  fixedSize: const Size.square(22),
                                  minimumSize: Size.zero,
                                  padding: EdgeInsets.zero,
                                  iconSize: 14,
                                  shape: const CircleBorder(),
                                ),
                                onPressed: () => _finish(false),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
