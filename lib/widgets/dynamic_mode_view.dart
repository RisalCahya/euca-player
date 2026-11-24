import 'dart:async';
import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/gestures.dart' show kPrimaryMouseButton;
import 'package:flutter/material.dart';

import '../design_system.dart';

class DynamicModeView extends StatefulWidget {
  const DynamicModeView({
    required this.trackTitle,
    required this.artist,
    required this.source,
    required this.isPlaying,
    required this.artwork,
    required this.progressControl,
    required this.volume,
    required this.onVolumeChanged,
    required this.onPrevious,
    required this.onPlayPause,
    required this.onNext,
    required this.onRestore,
    required this.onResize,
    required this.onDragStart,
    super.key,
  });

  final String trackTitle;
  final String artist;
  final String source;
  final bool isPlaying;
  final Widget artwork;
  final Widget progressControl;
  final double volume;
  final ValueChanged<double>? onVolumeChanged;
  final VoidCallback? onPrevious;
  final VoidCallback? onPlayPause;
  final VoidCallback? onNext;
  final VoidCallback onRestore;
  final Future<void> Function(double width, double height) onResize;
  final Future<void> Function() onDragStart;

  @override
  State<DynamicModeView> createState() => _DynamicModeViewState();
}

class _DynamicModeViewState extends State<DynamicModeView>
    with SingleTickerProviderStateMixin {
  static const _compactSize = Size(230, 56);
  static const _expandedSize = Size(330, 86);

  late final AnimationController _controller;
  late final Animation<double> _expansion;
  Size? _pendingSize;
  bool _hovered = false;
  bool _resizeInFlight = false;
  bool _volumeExpanded = false;
  bool _volumeInteracting = false;
  Timer? _volumeHideTimer;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addStatusListener(_handleStatusChanged);
    _expansion = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
  }

  @override
  void dispose() {
    _volumeHideTimer?.cancel();
    _controller
      ..removeStatusListener(_handleStatusChanged)
      ..dispose();
    super.dispose();
  }

  // The native window is resized only at the edges of the animation: it grows
  // before the pill expands and shrinks after the pill has collapsed. The
  // transparent surface keeps the pill shape drawn by Flutter alone, so the
  // window never has to follow the animation frame by frame.
  void _handleStatusChanged(AnimationStatus status) {
    if (status == AnimationStatus.dismissed) {
      _volumeHideTimer?.cancel();
      if (_volumeExpanded) {
        setState(() {
          _volumeExpanded = false;
          _volumeInteracting = false;
        });
      }
      _queueResize(_compactSize);
    }
  }

  void _showVolumeControl() {
    _volumeHideTimer?.cancel();
    if (_volumeExpanded) return;
    setState(() => _volumeExpanded = true);
  }

  void _hideVolumeControl({bool immediate = false}) {
    _volumeHideTimer?.cancel();
    if (_volumeInteracting && !immediate) return;
    if (!_volumeExpanded) return;
    if (immediate) {
      setState(() => _volumeExpanded = false);
      return;
    }
    _volumeHideTimer = Timer(const Duration(milliseconds: 450), () {
      if (!mounted || _volumeInteracting) return;
      setState(() => _volumeExpanded = false);
    });
  }

  void _finishVolumeInteraction() {
    _volumeInteracting = false;
    _hideVolumeControl();
  }

  void _queueResize(Size size) {
    _pendingSize = size;
    if (!_resizeInFlight) _dispatchResize();
  }

  void _dispatchResize() {
    final size = _pendingSize;
    if (!mounted || size == null || _resizeInFlight) return;
    _pendingSize = null;
    _resizeInFlight = true;
    unawaited(_performResize(size));
  }

  Future<void> _performResize(Size size) async {
    try {
      await widget.onResize(size.width, size.height);
    } catch (error, stack) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'dynamic mode',
          context: ErrorDescription('while resizing the Dynamic Mode window'),
        ),
      );
    } finally {
      _resizeInFlight = false;
      if (mounted && _pendingSize != null) _dispatchResize();
    }
  }

  void _setHovered(bool hovered) {
    if (hovered == _hovered) return;
    _hovered = hovered;
    if (hovered) {
      _queueResize(_expandedSize);
      _controller.forward();
    } else {
      _controller.reverse();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topLeft,
      child: MouseRegion(
        key: const ValueKey('dynamic-mode-hover-region'),
        onEnter: (_) => _setHovered(true),
        onExit: (_) => _setHovered(false),
        onHover: (_) => _setHovered(true),
        child: AnimatedBuilder(
          animation: _expansion,
          builder: (context, child) {
            final width =
                _compactSize.width +
                (_expandedSize.width - _compactSize.width) * _expansion.value;
            final height =
                _compactSize.height +
                (_expandedSize.height - _compactSize.height) * _expansion.value;
            return SizedBox(
              key: const ValueKey('dynamic-mode-pill'),
              width: width,
              height: height,
              child: child,
            );
          },
          child: _buildPill(),
        ),
      ),
    );
  }

  Widget _buildPill() {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF182436), Color(0xFF0D2529)],
        ),
        border: Border.all(color: EucaColors.cyan.withValues(alpha: 0.18)),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final expanded =
              _expansion.value > 0.8 &&
              constraints.maxWidth >= 300 &&
              constraints.maxHeight >= 80;
          return Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Listener(
                          key: const ValueKey('dynamic-drag-area'),
                          behavior: HitTestBehavior.opaque,
                          onPointerDown: (event) {
                            if (event.kind == PointerDeviceKind.mouse &&
                                event.buttons == kPrimaryMouseButton) {
                              unawaited(widget.onDragStart());
                            }
                          },
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius: BorderRadius.circular(8),
                                child: SizedBox(
                                  width: 34,
                                  height: 34,
                                  child: widget.artwork,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widget.trackTitle,
                                      key: const ValueKey(
                                        'dynamic-track-title',
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      expanded
                                          ? '${widget.artist} · ${widget.source}'
                                          : widget.artist,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Colors.white70,
                                        fontSize: 9,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (widget.isPlaying && !expanded)
                        const _AudioIndicator(
                          key: ValueKey('dynamic-audio-indicator'),
                        ),
                      if (expanded) ...[
                        Opacity(
                          opacity: ((_expansion.value - 0.8) / 0.2).clamp(
                            0.0,
                            1.0,
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              _controlButton(
                                key: const ValueKey('dynamic-previous'),
                                tooltip: 'Previous',
                                onPressed: widget.onPrevious,
                                icon: Icons.skip_previous_rounded,
                              ),
                              _controlButton(
                                key: const ValueKey('dynamic-play-pause'),
                                tooltip: widget.isPlaying ? 'Pause' : 'Play',
                                onPressed: widget.onPlayPause,
                                icon: widget.isPlaying
                                    ? Icons.pause_circle_filled_rounded
                                    : Icons.play_circle_fill_rounded,
                                color: EucaColors.cyan,
                              ),
                              _controlButton(
                                key: const ValueKey('dynamic-next'),
                                tooltip: 'Next',
                                onPressed: widget.onNext,
                                icon: Icons.skip_next_rounded,
                              ),
                              _controlButton(
                                key: const ValueKey('dynamic-mode-restore'),
                                tooltip: 'Return to Normal Mode',
                                onPressed: widget.onRestore,
                                icon: Icons.open_in_full_rounded,
                                size: 14,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (expanded) ...[
                  SizedBox(
                    height: 22,
                    child: Row(
                      children: [
                        Expanded(child: widget.progressControl),
                        const SizedBox(width: 6),
                        _buildVolumeControl(),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildVolumeControl() {
    final volumePercent = (widget.volume * 100).round();
    return MouseRegion(
      key: const ValueKey('dynamic-volume-region'),
      onEnter: (_) => _showVolumeControl(),
      onExit: (_) => _hideVolumeControl(immediate: false),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 160),
        switchInCurve: Curves.easeOutCubic,
        switchOutCurve: Curves.easeInCubic,
        child: _volumeExpanded
            ? Row(
                key: const ValueKey('dynamic-volume-expanded'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    key: const ValueKey('dynamic-volume-button'),
                    tooltip: 'Volume',
                    onPressed: () => _finishVolumeInteraction(),
                    constraints: const BoxConstraints.tightFor(
                      width: 24,
                      height: 22,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      widget.volume <= 0
                          ? Icons.volume_mute_rounded
                          : widget.volume < 0.5
                          ? Icons.volume_down_rounded
                          : Icons.volume_up_rounded,
                      size: 16,
                      color: Colors.white70,
                    ),
                  ),
                  SizedBox(
                    width: 68,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        activeTrackColor: EucaColors.cyan,
                        inactiveTrackColor: Colors.white24,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 5,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 9,
                        ),
                        overlayColor: EucaColors.cyan.withValues(alpha: 0.14),
                      ),
                      child: Slider(
                        key: const ValueKey('dynamic-volume'),
                        semanticFormatterCallback: (value) =>
                            'Volume ${(value * 100).round()}%',
                        min: 0,
                        max: 1,
                        value: widget.volume.clamp(0.0, 1.0),
                        onChangeStart: (_) =>
                            setState(() => _volumeInteracting = true),
                        onChanged: widget.onVolumeChanged,
                        onChangeEnd: (_) => _finishVolumeInteraction(),
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 25,
                    child: Text(
                      '$volumePercent%',
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 8,
                      ),
                    ),
                  ),
                ],
              )
            : IconButton(
                key: const ValueKey('dynamic-volume-button'),
                tooltip: 'Volume',
                onPressed: _showVolumeControl,
                constraints: const BoxConstraints.tightFor(
                  width: 24,
                  height: 22,
                ),
                padding: EdgeInsets.zero,
                icon: Icon(
                  widget.volume <= 0
                      ? Icons.volume_mute_rounded
                      : widget.volume < 0.5
                      ? Icons.volume_down_rounded
                      : Icons.volume_up_rounded,
                  size: 16,
                  color: Colors.white70,
                ),
              ),
      ),
    );
  }

  Widget _controlButton({
    required Key key,
    required String tooltip,
    required VoidCallback? onPressed,
    required IconData icon,
    Color color = Colors.white70,
    double size = 20,
  }) {
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      constraints: const BoxConstraints.tightFor(width: 27, height: 32),
      padding: EdgeInsets.zero,
      icon: Icon(icon, size: size, color: color),
    );
  }
}

class _AudioIndicator extends StatefulWidget {
  const _AudioIndicator({super.key});

  @override
  State<_AudioIndicator> createState() => _AudioIndicatorState();
}

class _AudioIndicatorState extends State<_AudioIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 680),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, child) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List.generate(4, (index) {
            final phase = (_controller.value + index * 0.2) % 1;
            return Container(
              width: 3,
              height: 7 + 11 * (phase < 0.5 ? phase * 2 : (1 - phase) * 2),
              margin: const EdgeInsets.symmetric(horizontal: 2),
              decoration: BoxDecoration(
                color: EucaColors.cyan,
                borderRadius: BorderRadius.circular(2),
              ),
            );
          }),
        );
      },
    );
  }
}
