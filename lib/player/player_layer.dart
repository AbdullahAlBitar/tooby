import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/navigation.dart';
import '../core/theme/app_colors.dart';
import 'panels/rename_panel.dart';
import 'panels/settings_panel.dart';
import 'panels/tags_panel.dart';
import 'player_service.dart';
import 'watch_content.dart';
import 'widgets/player_controls.dart';
import 'widgets/seek_bar.dart';

/// The app-wide player. Sits above the root navigator (see `MaterialApp.builder`)
/// and morphs between the expanded watch page, the docked mini-player,
/// fullscreen and PIP.
///
/// It has its own [Overlay] so text fields and tooltips work inside it, and
/// uses in-layer panels instead of dialogs/routes, which would otherwise open
/// *behind* the player.
class PlayerLayer extends StatelessWidget {
  const PlayerLayer({super.key});

  @override
  Widget build(BuildContext context) {
    return Overlay(
      initialEntries: [OverlayEntry(builder: (_) => const _PlayerShell())],
    );
  }
}

class _PlayerShell extends ConsumerStatefulWidget {
  const _PlayerShell();

  @override
  ConsumerState<_PlayerShell> createState() => _PlayerShellState();
}

class _PlayerShellState extends ConsumerState<_PlayerShell>
    with TickerProviderStateMixin {
  /// 0 = expanded, 1 = mini-player.
  late final AnimationController _t = AnimationController(
    vsync: this,
    value: 1,
    duration: const Duration(milliseconds: 280),
  );
  final GlobalKey _videoKey = GlobalKey();

  /// Scroll offset of the content under the video; scrolling up shrinks
  /// the video (down to a quarter of the screen).
  final ValueNotifier<double> _contentScroll = ValueNotifier<double>(0);
  int? _lastSession;

  bool _dragging = false;
  double? _lastTarget;
  double _dragRange = 1;

  // ── Floating mini window ──
  /// Which corner the floating window rests in.
  bool _cornerRight = true;
  bool _cornerBottom = true;

  /// Window position while the user drags it (null = resting in its corner).
  Offset? _floatDrag;

  /// Pinch-to-resize factor of the floating window (1 = default size).
  double _floatScale = 1;
  double _scaleAtStart = 1;
  bool _pinched = false;

  /// Snap-to-corner animation after a drag.
  late final AnimationController _snapC = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 260),
  );
  Animation<Offset>? _snapAnim;

  /// Last computed geometry, used when a drag ends.
  _FloatGeometry? _geom;

  @override
  void dispose() {
    _t.dispose();
    _snapC.dispose();
    _contentScroll.dispose();
    super.dispose();
  }

  void _animateTo(double target) {
    _lastTarget = target;
    _t.animateTo(target, curve: Curves.easeOutCubic);
  }

  void _syncWithService(PlayerService service) {
    final target = service.isExpanded ? 0.0 : 1.0;
    if (_dragging || _lastTarget == target) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_dragging) _animateTo(target);
    });
    _lastTarget = target;
  }

  // Drag down on the expanded video.
  void _onExpandedDrag(double dy) {
    _dragging = true;
    _t.value = (_t.value + dy / _dragRange).clamp(0.0, 1.0);
  }

  void _onExpandedDragEnd(double velocity) {
    _dragging = false;
    final service = ref.read(playerServiceProvider);
    if (velocity > 700 || _t.value > 0.35) {
      _animateTo(1);
      service.minimize();
    } else {
      _animateTo(0);
    }
  }

  // Floating window: one finger moves it, two fingers resize it (like PIP).
  void _onFloatScaleStart(ScaleStartDetails d) {
    final g = _geom;
    if (g == null) return;
    _snapC.stop();
    _scaleAtStart = _floatScale;
    _pinched = false;
    setState(() => _floatDrag = g.current);
  }

  void _onFloatScaleUpdate(ScaleUpdateDetails d) {
    final g = _geom;
    if (_floatDrag == null || g == null) return;
    var pos = _floatDrag! + d.focalPointDelta;
    var scale = _floatScale;
    if (d.pointerCount >= 2) {
      _pinched = true;
      scale = (_scaleAtStart * d.scale).clamp(g.minScale, g.maxScale);
      // Resize around the window's centre.
      final oldSize = g.base * _floatScale;
      final newSize = g.base * scale;
      pos -= Offset(
        (newSize.width - oldSize.width) / 2,
        (newSize.height - oldSize.height) / 2,
      );
    }
    setState(() {
      _floatScale = scale;
      _floatDrag = pos;
    });
  }

  void _onFloatScaleEnd(ScaleEndDetails d) {
    final g = _geom;
    final pos = _floatDrag;
    if (g == null || pos == null) return;

    // Flung or dragged mostly off the side: close the player.
    final offLeft = pos.dx < -g.size.width * 0.35;
    final offRight = pos.dx > g.screen.width - g.size.width * 0.65;
    if (!_pinched && (offLeft || offRight)) {
      setState(() => _floatDrag = null);
      ref.read(playerServiceProvider).close();
      return;
    }

    // Snap to the nearest corner, taking the fling direction into account.
    final projected = pos + d.velocity.pixelsPerSecond * 0.12;
    _cornerRight = projected.dx + g.size.width / 2 > g.screen.width / 2;
    _cornerBottom = projected.dy + g.size.height / 2 > g.screen.height / 2;
    final target = g.cornerFor(_cornerRight, _cornerBottom);
    _snapAnim = Tween<Offset>(
      begin: pos,
      end: target,
    ).animate(CurvedAnimation(parent: _snapC, curve: Curves.easeOutCubic));
    setState(() => _floatDrag = null);
    _snapC.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final service = ref.watch(playerServiceProvider);
    if (!service.isActive) {
      _lastTarget = null;
      if (_t.value != 1) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _t.value = 1;
        });
      }
      return const SizedBox.shrink();
    }
    _syncWithService(service);
    if (_lastSession != service.sessionId) {
      // New video: start with the full-size player again.
      _lastSession = service.sessionId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _contentScroll.value = 0;
      });
    }

    return Material(
      type: MaterialType.transparency,
      child: ListenableBuilder(
        listenable: Listenable.merge([
          RootRouteObserver.instance.isAtRoot,
          RootRouteObserver.instance.hasPopup,
          _t,
          _snapC,
          _contentScroll,
        ]),
        builder: (context, _) {
          final layout = _buildLayout(
            context,
            service,
            RootRouteObserver.instance.isAtRoot.value,
          );
          final hide =
              RootRouteObserver.instance.hasPopup.value &&
              !service.isExpanded &&
              !service.isFullscreen;
          return IgnorePointer(
            ignoring: hide,
            child: AnimatedOpacity(
              opacity: hide ? 0 : 1,
              duration: const Duration(milliseconds: 150),
              child: layout,
            ),
          );
        },
      ),
    );
  }

  Widget _buildLayout(
    BuildContext context,
    PlayerService service,
    bool atRoot,
  ) {
    final mq = MediaQuery.of(context);
    final size = mq.size;
    final W = size.width;
    final H = size.height;
    final pad = mq.viewPadding;
    final fs = service.isFullscreen || service.isInPip;
    final t = fs ? 0.0 : _t.value;

    // ── Geometry ──
    final player = service.player;
    final vw = (player.state.width ?? 16).toDouble();
    final vh = (player.state.height ?? 9).toDouble();
    final aspect = (vw > 0 && vh > 0) ? vw / vh : 16 / 9;
    // Wide videos get at least a 16:9 box, tall ones up to 60% of the screen.
    // (Both limits are kept in order so this also works in landscape.)
    final minBox = math.min(W * 9 / 16, H * 0.6);
    final boxH = (W / aspect)
        .clamp(minBox, math.max(minBox, H * 0.6))
        .toDouble();

    // Scrolling the content up shrinks the video to at most 1/4 of the screen.
    final collapsedH = math.min(boxH, H / 4);
    final maxCollapse = boxH - collapsedH;
    final videoH = boxH - _contentScroll.value.clamp(0.0, maxCollapse);

    final bottomInset = (atRoot ? kAppNavBarHeight : 0) + pad.bottom;

    // Floating window size follows the video's shape.
    final double baseW, baseH;
    if (aspect >= 1) {
      baseW = (W * 0.5).clamp(160.0, 320.0);
      baseH = baseW / aspect.clamp(1.0, 2.4);
    } else {
      baseH = (W * 0.55).clamp(180.0, 340.0);
      baseW = baseH * aspect.clamp(0.42, 1.0);
    }
    // Pinch limits: from ~110px wide up to almost the full screen width.
    final top = pad.top + 12;
    final bottom = H - bottomInset - 12;
    final minScale = math.min(1.0, 110 / baseW);
    final maxScale = math.max(
      1.0,
      math.min((W - 24) / baseW, (bottom - top) * 0.7 / baseH),
    );
    final scale = _floatScale.clamp(minScale, maxScale);
    final fw = baseW * scale;
    final fh = baseH * scale;
    final geom = _FloatGeometry(
      screen: Size(W, H),
      base: Size(baseW, baseH),
      size: Size(fw, fh),
      minScale: minScale,
      maxScale: maxScale,
      top: top,
      bottom: bottom,
    );
    final floatPos =
        _floatDrag ??
        (_snapC.isAnimating && _snapAnim != null
            ? _snapAnim!.value
            : geom.cornerFor(_cornerRight, _cornerBottom));
    _geom = geom..current = floatPos;
    _dragRange = floatPos.dy.clamp(1.0, double.infinity);

    final containerLeft = lerpDouble(0, floatPos.dx, t)!;
    final containerTop = lerpDouble(0, floatPos.dy, t)!;
    final containerW = lerpDouble(W, fw, t)!;
    final containerH = lerpDouble(H, fh, t)!;
    final radius = lerpDouble(0, 12, t)!;

    final Rect videoRect = fs
        ? Rect.fromLTWH(0, 0, W, H)
        : Rect.fromLTWH(
            0,
            lerpDouble(pad.top, 0, t)!,
            lerpDouble(W, fw, t)!,
            lerpDouble(videoH, fh, t)!,
          );

    final contentOpacity = (1 - t * 2.5).clamp(0.0, 1.0);
    final isMini = t > 0.98;
    final isExpandedFully = t < 0.02;

    final contentTop = pad.top + videoH;

    return Stack(
      children: [
        Positioned(
          left: containerLeft,
          width: containerW,
          top: containerTop,
          height: containerH,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: t > 0.5
                  ? const [
                      BoxShadow(
                        color: Colors.black54,
                        blurRadius: 16,
                        offset: Offset(0, 6),
                      ),
                    ]
                  : null,
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: ColoredBox(
                color: fs
                    ? Colors.black
                    : Color.lerp(
                        AppColors.surface,
                        AppColors.surfaceContainerHigh,
                        t,
                      )!,
                child: Stack(
                  clipBehavior: Clip.hardEdge,
                  children: [
                    // Black strip behind the status bar while expanded.
                    if (!fs && t < 1)
                      Positioned(
                        top: 0,
                        left: 0,
                        right: 0,
                        height: pad.top * (1 - t),
                        child: const ColoredBox(color: Colors.black),
                      ),

                    // Watch page content (title, tags, up next).
                    if (!fs)
                      Positioned(
                        top: contentTop,
                        left: 0,
                        width: W,
                        height: H - contentTop,
                        child: IgnorePointer(
                          ignoring: !isExpandedFully,
                          child: Opacity(
                            opacity: contentOpacity,
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: WatchContent(
                                    key: ValueKey(service.sessionId),
                                    service: service,
                                    scrollOffset: _contentScroll,
                                    maxCollapse: maxCollapse,
                                  ),
                                ),
                                if (service.panel == PlayerPanel.tags ||
                                    service.panel == PlayerPanel.rename)
                                  Positioned.fill(
                                    child: _SlideUpPanel(
                                      key: ValueKey(service.panel),
                                      child: service.panel == PlayerPanel.tags
                                          ? TagsPanel(service: service)
                                          : RenamePanel(service: service),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ),

                    // Video + gesture controls.
                    Positioned.fromRect(
                      rect: videoRect,
                      child: ColoredBox(
                        color: Colors.black,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            KeyedSubtree(
                              key: _videoKey,
                              child: Video(
                                controller: service.videoController,
                                controls: NoVideoControls,
                                fit: service.fit,
                                fill: Colors.black,
                                wakelock: false,
                                pauseUponEnteringBackgroundMode: false,
                                resumeUponEnteringForegroundMode: false,
                              ),
                            ),
                            // Keep the controls mounted during the whole drag,
                            // otherwise the drag-end event is lost and the
                            // player gets stuck half-way.
                            if (!service.isInPip)
                              IgnorePointer(
                                ignoring: !isExpandedFully && !fs,
                                child: Opacity(
                                  opacity: (1 - t * 4).clamp(0.0, 1.0),
                                  child: PlayerControlsOverlay(
                                    key: ValueKey('controls-$fs'),
                                    service: service,
                                    fullscreen: service.isFullscreen,
                                    onDragDown: _onExpandedDrag,
                                    onDragDownEnd: _onExpandedDragEnd,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),

                    // Floating window: drag anywhere, tap for controls.
                    if (!fs && isMini)
                      Positioned.fill(
                        child: _FloatingControls(
                          key: ValueKey(service.sessionId),
                          service: service,
                          onScaleStart: _onFloatScaleStart,
                          onScaleUpdate: _onFloatScaleUpdate,
                          onScaleEnd: _onFloatScaleEnd,
                        ),
                      ),

                    // Settings sheet (works in portrait and fullscreen).
                    if (service.panel == PlayerPanel.settings &&
                        (isExpandedFully || fs))
                      Positioned.fill(child: SettingsSheet(service: service)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Size and resting corners of the floating mini window.
class _FloatGeometry {
  final Size screen;

  /// Default (unscaled) window size.
  final Size base;
  final Size size;
  final double minScale;
  final double maxScale;
  final double top;
  final double bottom;
  Offset current = Offset.zero;

  _FloatGeometry({
    required this.screen,
    required this.base,
    required this.size,
    required this.minScale,
    required this.maxScale,
    required this.top,
    required this.bottom,
  });

  Offset cornerFor(bool right, bool bottomCorner) {
    const margin = 12.0;
    final x = right ? screen.width - size.width - margin : margin;
    final y = bottomCorner ? bottom - size.height : top;
    return Offset(x, math.max(top, y));
  }
}

/// Controls on the floating mini window, laid out like Android PIP:
/// expand (top-left), close (top-right), previous / play-pause / next.
class _FloatingControls extends StatefulWidget {
  final PlayerService service;
  final GestureScaleStartCallback onScaleStart;
  final GestureScaleUpdateCallback onScaleUpdate;
  final GestureScaleEndCallback onScaleEnd;

  const _FloatingControls({
    super.key,
    required this.service,
    required this.onScaleStart,
    required this.onScaleUpdate,
    required this.onScaleEnd,
  });

  @override
  State<_FloatingControls> createState() => _FloatingControlsState();
}

class _FloatingControlsState extends State<_FloatingControls> {
  bool _visible = false;
  Timer? _hideTimer;

  @override
  void dispose() {
    _hideTimer?.cancel();
    super.dispose();
  }

  void _toggle() {
    setState(() => _visible = !_visible);
    if (_visible) _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _visible = false);
    });
  }

  VoidCallback _act(VoidCallback action) => () {
    action();
    _scheduleHide();
  };

  @override
  Widget build(BuildContext context) {
    final service = widget.service;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _toggle,
      onScaleStart: widget.onScaleStart,
      onScaleUpdate: widget.onScaleUpdate,
      onScaleEnd: widget.onScaleEnd,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            ignoring: !_visible,
            child: AnimatedOpacity(
              opacity: _visible ? 1 : 0,
              duration: const Duration(milliseconds: 150),
              child: Stack(
                children: [
                  const Positioned.fill(
                    child: IgnorePointer(
                      child: ColoredBox(color: Colors.black54),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    left: 0,
                    child: _button(
                      Icons.open_in_full_rounded,
                      service.expand,
                      'Expand',
                    ),
                  ),
                  Positioned(
                    top: 0,
                    right: 0,
                    child: _button(Icons.close_rounded, service.close, 'Close'),
                  ),
                  Center(
                    child: FittedBox(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _button(
                            Icons.skip_previous_rounded,
                            _act(service.playPrevious),
                            'Previous',
                          ),
                          StreamBuilder<bool>(
                            stream: service.player.stream.playing,
                            initialData: service.player.state.playing,
                            builder: (context, snap) => _button(
                              (snap.data ?? false)
                                  ? Icons.pause_rounded
                                  : Icons.play_arrow_rounded,
                              _act(service.togglePlay),
                              'Play / pause',
                              size: 36,
                            ),
                          ),
                          _button(
                            Icons.skip_next_rounded,
                            service.hasNext ? _act(service.playNext) : null,
                            'Next',
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: IgnorePointer(
              child: ThinProgressLine(player: service.player),
            ),
          ),
        ],
      ),
    );
  }

  Widget _button(
    IconData icon,
    VoidCallback? onTap,
    String tooltip, {
    double size = 24,
  }) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      icon: Icon(
        icon,
        size: size,
        color: onTap == null ? Colors.white30 : Colors.white,
      ),
    );
  }
}

/// Slides its child up from the bottom when first shown.
class _SlideUpPanel extends StatelessWidget {
  final Widget child;
  const _SlideUpPanel({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 1, end: 0),
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, v, child) =>
          FractionalTranslation(translation: Offset(0, v), child: child),
      child: Material(
        color: AppColors.surfaceContainer,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
    );
  }
}
