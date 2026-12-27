import 'package:canvas_danmaku/utils/utils.dart';
import 'package:flutter/material.dart';
import 'models/danmaku_item.dart';
import 'scroll_danmaku_painter.dart';
import 'special_danmaku_painter.dart';
import 'static_danmaku_painter.dart';
import 'danmaku_controller.dart';
import 'models/danmaku_option.dart';
import '/models/danmaku_content_item.dart';
import 'dart:math';
import 'danmaku_capture.dart';
import 'danmaku_capture_painter.dart';
import 'danmaku_emoji_cache.dart';

class DanmakuScreen extends StatefulWidget {
  // 创建Screen后返回控制器
  final Function(DanmakuController) createdController;
  final DanmakuOption option;
  final DanmakuCaptureController? captureController;

  const DanmakuScreen({
    required this.createdController,
    required this.option,
    this.captureController,
    super.key,
  });

  @override
  State<DanmakuScreen> createState() => _DanmakuScreenState();
}

class _DanmakuScreenState extends State<DanmakuScreen>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  /// 视图宽度
  double _viewWidth = 0;

  /// 弹幕控制器
  late DanmakuController _controller;

  /// 弹幕动画控制器
  late AnimationController _animationController;

  /// 静态弹幕动画控制器
  late AnimationController _staticAnimationController;

  /// 弹幕配置
  DanmakuOption _option = DanmakuOption();

  /// 滚动弹幕
  final List<DanmakuItem> _scrollDanmakuItems = [];
  final Map<double, Set<DanmakuItem>> _scrollItemsByTrack = {};

  /// 顶部弹幕
  final List<DanmakuItem> _topDanmakuItems = [];

  /// 底部弹幕
  final List<DanmakuItem> _bottomDanmakuItems = [];

  /// 高级弹幕
  final List<DanmakuItem> _specialDanmakuItems = [];
  bool _addingBatch = false;
  bool _batchNeedsStaticRepaint = false;

  /// 弹幕高度
  late double _danmakuHeight;

  /// 弹幕轨道数
  int _trackCount = 0;

  /// 弹幕轨道位置
  final List<double> _trackYPositions = [];
  Size? _trackLayoutSize;
  double? _trackHeight;

  late final _random = Random();

  /// 内部计时器
  int get _tick => _stopwatch.elapsedMilliseconds;

  final _stopwatch = Stopwatch();

  /// 运行状态
  bool _running = true;
  bool _cleanupLoopRunning = false;

  bool get _hasDanmakuItems =>
      _scrollDanmakuItems.isNotEmpty ||
      _topDanmakuItems.isNotEmpty ||
      _bottomDanmakuItems.isNotEmpty ||
      _specialDanmakuItems.isNotEmpty;

  late final _emojiCache = DanmakuEmojiCache(onChanged: () {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    widget.captureController?.addListener(_onCaptureControllerChanged);
    _option = widget.option;
    _controller = DanmakuController(
      onAddDanmaku: addDanmaku,
      onAddDanmakuBatch: addDanmakuBatch,
      onUpdateOption: updateOption,
      onPause: pause,
      onResume: resume,
      onClear: clearDanmakus,
    );
    _controller.option = _option;
    widget.createdController.call(_controller);

    _animationController = AnimationController(
      vsync: this,
      duration: Duration(seconds: _option.duration),
    )..addListener(_advanceScroll);

    _staticAnimationController = AnimationController(
      vsync: this,
      duration: Duration(seconds: _option.duration),
    );

    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didUpdateWidget(covariant DanmakuScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.captureController != widget.captureController) {
      oldWidget.captureController?.removeListener(_onCaptureControllerChanged);
      widget.captureController?.addListener(_onCaptureControllerChanged);
    }
    if (!_isSameOption(oldWidget.option, widget.option)) {
      updateOption(widget.option);
    }
  }

  void _onCaptureControllerChanged() {
    if (mounted) setState(() {});
  }

  /// 处理 Android/iOS 应用后台或熄屏导致的动画问题
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      pause();
    } else if (state == AppLifecycleState.resumed) {
      resume();
    }
  }

  @override
  void dispose() {
    _running = false;
    _controller.running = false;
    widget.captureController?.removeListener(_onCaptureControllerChanged);
    WidgetsBinding.instance.removeObserver(this);
    _animationController.dispose();
    _staticAnimationController.dispose();
    _emojiCache.dispose();
    _stopwatch.stop();
    super.dispose();
  }

  /// 添加弹幕
  void addDanmaku(DanmakuContentItem content) {
    if (!_running || !mounted) {
      return;
    }
    if (_trackCount <= 0) {
      return;
    }
    switch (content.type) {
      case DanmakuItemType.scroll:
        if (_option.hideScroll ||
            (!content.selfSend && _atVisibleScrollLimit())) {
          return;
        }
        break;
      case DanmakuItemType.top:
        if (_option.hideTop) return;
        break;
      case DanmakuItemType.bottom:
        if (_option.hideBottom) return;
        break;
      case DanmakuItemType.special:
        if (_option.hideSpecial) return;
        break;
    }
    if (content.type == DanmakuItemType.special) {
      (content as SpecialDanmakuContentItem).painterCache = TextPainter(
        text: TextSpan(
          text: content.text,
          style: TextStyle(
            color: content.color,
            fontSize: content.fontSize,
            fontWeight: FontWeight.values[_option.fontWeight],
            fontFamily: _option.fontFamily,
            shadows: content.hasStroke
                ? [
                    Shadow(
                      color: Colors.black.withValues(
                        alpha: content.alphaTween?.begin ?? content.color.a,
                      ),
                      blurRadius: 2,
                    ),
                  ]
                : null,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      _specialDanmakuItems.add(
        DanmakuItem(
          width: 0,
          height: 0,
          creationTime: _tick,
          content: content,
          paragraph: null,
          strokeParagraph: null,
        ),
      );
    } else {
      final layout = Utils.prepareContent(
        content,
        _option.fontSize,
        _option.fontWeight,
        _option.emojiScale,
        _option.fontFamily,
        _option.showStroke,
      );
      final yPosition = _findTrack(content, layout.size.width);
      if (yPosition == null) return;

      final item = DanmakuItem(
        yPosition: yPosition,
        xPosition: _viewWidth,
        width: layout.size.width,
        height: layout.size.height,
        creationTime: _tick,
        content: content,
        paragraph: layout.paragraph,
        strokeParagraph: layout.strokeParagraph,
      );
      switch (content.type) {
        case DanmakuItemType.scroll:
          _scrollDanmakuItems.add(item);
          (_scrollItemsByTrack[yPosition] ??= {}).add(item);
          break;
        case DanmakuItemType.top:
          _topDanmakuItems.add(item);
          break;
        case DanmakuItemType.bottom:
          _bottomDanmakuItems.add(item);
          break;
        case DanmakuItemType.special:
          break;
      }
      _emojiCache.precache(Utils.imageUrlsForContent(content));
    }
    switch (content.type) {
      case DanmakuItemType.top:
      case DanmakuItemType.bottom:
        // 重绘静态弹幕
        if (_addingBatch) {
          _batchNeedsStaticRepaint = true;
        } else {
          setState(() {});
        }
        break;
      case DanmakuItemType.scroll:
      case DanmakuItemType.special:
        if (content.type == DanmakuItemType.special &&
            _specialDanmakuItems.length == 1) {
          setState(() {});
        }
        if (!_animationController.isAnimating &&
            (_scrollDanmakuItems.isNotEmpty ||
                _specialDanmakuItems.isNotEmpty)) {
          _startAnimation();
        }
        break;
    }
    if (_hasDanmakuItems) {
      _startTick();
    }
  }

  void addDanmakuBatch(List<DanmakuContentItem> contents) {
    if (!_running || !mounted || contents.isEmpty) return;
    _addingBatch = true;
    try {
      for (final content in contents) {
        addDanmaku(content);
      }
    } finally {
      _addingBatch = false;
      if (_batchNeedsStaticRepaint && mounted) {
        _batchNeedsStaticRepaint = false;
        setState(() {});
      } else {
        _batchNeedsStaticRepaint = false;
      }
    }
  }

  Duration _lastFrameTime = Duration.zero;

  void _startAnimation() {
    _lastFrameTime = Duration.zero;
    _animationController.repeat();
  }

  // Advance once per vsync, even when the video texture causes extra paints.
  // lastElapsedDuration stays monotonic across animation repeat boundaries.
  void _advanceScroll() {
    final elapsed = _animationController.lastElapsedDuration;
    if (elapsed == null) return;
    final delta = (elapsed - _lastFrameTime).inMicroseconds;
    _lastFrameTime = elapsed;
    if (delta <= 0 || _scrollDanmakuItems.isEmpty) return;
    final fraction = delta / _animationController.duration!.inMicroseconds;
    for (final item in _scrollDanmakuItems) {
      item.xPosition -= fraction * (_viewWidth + item.width);
    }
  }

  /// 暂停
  void pause() {
    if (!mounted) return;
    if (_running) {
      setState(() {
        _running = false;
        _controller.running = false;
      });
      if (_animationController.isAnimating) {
        _animationController.stop();
      }
      if (_stopwatch.isRunning) {
        _stopwatch.stop();
      }
    }
  }

  /// 恢复
  void resume() {
    if (!mounted) return;
    if (!_running) {
      setState(() {
        _running = true;
        _controller.running = true;
      });
      if (!_animationController.isAnimating &&
          (_scrollDanmakuItems.isNotEmpty || _specialDanmakuItems.isNotEmpty)) {
        _startAnimation();
      }
      _startTick();
    }
  }

  /// 更新弹幕设置
  void updateOption(DanmakuOption option) {
    if (!mounted) return;
    bool needRestart = false;
    bool needClearParagraph = false;
    if (_animationController.isAnimating) {
      _animationController.stop();
      needRestart = true;
    }

    if (option.fontSize != _option.fontSize ||
        option.fontWeight != _option.fontWeight ||
        option.fontFamily != _option.fontFamily ||
        option.emojiScale != _option.emojiScale ||
        option.showStroke != _option.showStroke) {
      needClearParagraph = true;
    }
    if (option.duration != _option.duration) {
      _animationController.duration = Duration(seconds: option.duration);
      _staticAnimationController.duration = Duration(seconds: option.duration);
    }

    // 旧轨道上的弹幕不能继续占用新布局，尤其是降低行数或放大字体时。
    if (option.maxLines != _option.maxLines ||
        ((option.maxLines > 0 || _option.maxLines > 0) &&
            (needClearParagraph ||
                option.lineHeight != _option.lineHeight ||
                option.safeArea != _option.safeArea))) {
      _clearOrdinaryDanmakus();
    }

    /// 需要隐藏弹幕时清理已有弹幕
    if (option.hideScroll && !_option.hideScroll) {
      _clearScrollDanmakus();
    }
    if (option.hideTop && !_option.hideTop) {
      _topDanmakuItems.clear();
    }
    if (option.hideBottom && !_option.hideBottom) {
      _bottomDanmakuItems.clear();
    }
    if (option.hideSpecial && !_option.hideSpecial) {
      _specialDanmakuItems.clear();
    }
    _option = option;
    _controller.option = _option;

    /// 用新样式重算活动弹幕的完整单行布局和碰撞宽高。
    if (needClearParagraph) {
      _rebuildLayouts(_scrollDanmakuItems);
      _rebuildLayouts(_topDanmakuItems);
      _rebuildLayouts(_bottomDanmakuItems);
    }
    if (needRestart &&
        (_scrollDanmakuItems.isNotEmpty || _specialDanmakuItems.isNotEmpty)) {
      _startAnimation();
    }
    setState(() {});
  }

  void _rebuildLayouts(List<DanmakuItem> items) {
    for (final item in items) {
      final layout = Utils.prepareContent(
        item.content,
        _option.fontSize,
        _option.fontWeight,
        _option.emojiScale,
        _option.fontFamily,
        _option.showStroke,
      );
      item.width = layout.size.width;
      item.height = layout.size.height;
      item.paragraph = layout.paragraph;
      item.strokeParagraph = layout.strokeParagraph;
    }
  }

  void _clearOrdinaryDanmakus() {
    _clearScrollDanmakus();
    _topDanmakuItems.clear();
    _bottomDanmakuItems.clear();
    _emojiCache.discardQueued();
    _trackCount = 0;
    _trackYPositions.clear();
    if (_specialDanmakuItems.isEmpty) {
      _animationController.stop();
    }
  }

  void _clearScrollDanmakus() {
    _scrollDanmakuItems.clear();
    _scrollItemsByTrack.clear();
  }

  bool _isSameOption(DanmakuOption a, DanmakuOption b) {
    return a.fontSize == b.fontSize &&
        a.fontWeight == b.fontWeight &&
        a.fontFamily == b.fontFamily &&
        a.area == b.area &&
        a.maxLines == b.maxLines &&
        a.maxVisibleCount == b.maxVisibleCount &&
        a.lineHeight == b.lineHeight &&
        a.emojiScale == b.emojiScale &&
        a.duration == b.duration &&
        a.opacity == b.opacity &&
        a.hideTop == b.hideTop &&
        a.hideBottom == b.hideBottom &&
        a.hideScroll == b.hideScroll &&
        a.hideSpecial == b.hideSpecial &&
        a.showStroke == b.showStroke &&
        a.massiveMode == b.massiveMode &&
        a.safeArea == b.safeArea;
  }

  /// 清空弹幕
  void clearDanmakus() {
    if (!mounted) return;
    setState(() {
      _clearScrollDanmakus();
      _topDanmakuItems.clear();
      _bottomDanmakuItems.clear();
      _specialDanmakuItems.clear();
      _emojiCache.discardQueued();
    });
    _animationController.stop();
    _stopwatch.stop();
  }

  bool _atVisibleScrollLimit() {
    final limit = _option.maxVisibleCount;
    if (limit <= 0 || _scrollDanmakuItems.length < limit) return false;
    final viewHeight = _trackLayoutSize!.height;
    var visible = 0;
    for (final item in _scrollDanmakuItems) {
      // Include items just admitted at the right edge. Items that have left
      // the viewport may remain in the list until the next cleanup pass.
      if (item.xPosition <= _viewWidth &&
          item.xPosition + item.width >= 0 &&
          item.yPosition < viewHeight &&
          ++visible == limit) {
        return true;
      }
    }
    return false;
  }

  double? _findTrack(DanmakuContentItem content, double width) {
    for (final yPosition in _trackYPositions) {
      final canAdd = switch (content.type) {
        DanmakuItemType.scroll => _scrollCanAddToTrack(yPosition, width),
        DanmakuItemType.top => _topCanAddToTrack(yPosition),
        DanmakuItemType.bottom => _bottomCanAddToTrack(yPosition),
        DanmakuItemType.special => false,
      };
      if (canAdd) return yPosition;
    }
    if (content.type == DanmakuItemType.scroll) {
      if (content.selfSend) return _trackYPositions.first;
      if (_option.massiveMode) {
        return _trackYPositions[_random.nextInt(_trackYPositions.length)];
      }
    }
    return null;
  }

  /// 确定滚动弹幕是否可以添加
  bool _scrollCanAddToTrack(double yPosition, double newDanmakuWidth) {
    final track = _scrollItemsByTrack[yPosition];
    if (track == null) return true;
    for (final item in track) {
      final existingEndPosition = item.xPosition + item.width;
      // 先检查入场重叠，再检查更宽、更快的新弹幕是否会追上旧弹幕。
      if (_viewWidth - existingEndPosition < 0) {
        return false;
      }
      if (item.width < newDanmakuWidth &&
          1 - (_viewWidth - item.xPosition) / (item.width + _viewWidth) >
              _viewWidth / (_viewWidth + newDanmakuWidth)) {
        return false;
      }
    }
    return true;
  }

  /// 确定顶部弹幕是否可以添加
  bool _topCanAddToTrack(double yPosition) {
    for (var item in _topDanmakuItems) {
      if (item.yPosition == yPosition) {
        return false;
      }
    }
    return true;
  }

  /// 确定底部弹幕是否可以添加
  bool _bottomCanAddToTrack(double yPosition) {
    for (var item in _bottomDanmakuItems) {
      if (item.yPosition == yPosition) {
        return false;
      }
    }
    return true;
  }

  // 基于Stopwatch的计时器同步
  void _startTick() async {
    if (!_running || !_hasDanmakuItems) return;
    // A clear or pause may stop the clock while the cleanup task is asleep.
    _stopwatch.start();
    if (_cleanupLoopRunning) return;
    _cleanupLoopRunning = true;

    try {
      while (_running && mounted && _hasDanmakuItems) {
        await Future.delayed(const Duration(milliseconds: 100));
        if (!_running || !mounted) {
          break;
        }
        _scrollDanmakuItems.removeWhere((item) {
          if (item.xPosition + item.width >= 0) return false;
          final track = _scrollItemsByTrack[item.yPosition]!;
          track.remove(item);
          if (track.isEmpty) _scrollItemsByTrack.remove(item.yPosition);
          return true;
        });
        final staticDuration = _option.duration * 1000;
        final previousStaticCount =
            _topDanmakuItems.length + _bottomDanmakuItems.length;
        _topDanmakuItems.removeWhere(
          (item) => (_tick - item.creationTime) >= staticDuration,
        );
        _bottomDanmakuItems.removeWhere(
          (item) => (_tick - item.creationTime) >= staticDuration,
        );
        final hadSpecial = _specialDanmakuItems.isNotEmpty;
        _specialDanmakuItems.removeWhere(
          (item) =>
              (_tick - item.creationTime) >=
              (item.content as SpecialDanmakuContentItem).duration,
        );
        if (_scrollDanmakuItems.isEmpty &&
            _specialDanmakuItems.isEmpty &&
            _animationController.isAnimating) {
          _animationController.stop();
        }
        final staticCount =
            _topDanmakuItems.length + _bottomDanmakuItems.length;
        if (staticCount != previousStaticCount ||
            (hadSpecial && _specialDanmakuItems.isEmpty)) {
          setState(() {});
        }
      }
    } finally {
      _cleanupLoopRunning = false;
      _stopwatch.stop();
      if (_running && mounted && _hasDanmakuItems) {
        _startTick();
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    /// 计算弹幕轨道
    final textPainter = TextPainter(
      text: TextSpan(
        text: '弹幕',
        style: TextStyle(
          fontSize: _option.fontSize,
          fontFamily: _option.fontFamily,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    _danmakuHeight = textPainter.height;
    textPainter.dispose();
    return LayoutBuilder(
      builder: (context, constraints) {
        final contentHeight = max(
          _danmakuHeight,
          _option.fontSize * _option.emojiScale,
        );
        final trackHeight = contentHeight * _option.lineHeight.clamp(1.0, 3.0);

        /// 计算视图宽度
        if (constraints.maxWidth != _viewWidth) {
          _viewWidth = constraints.maxWidth;
        }

        final layoutSize = Size(constraints.maxWidth, constraints.maxHeight);
        if (_option.maxLines > 0 &&
            _trackLayoutSize != null &&
            (_trackLayoutSize != layoutSize || _trackHeight != trackHeight)) {
          _clearOrdinaryDanmakus();
        }
        _trackLayoutSize = layoutSize;
        _trackHeight = trackHeight;

        if (_option.maxLines > 0) {
          final availableTracks =
              (constraints.maxHeight / trackHeight).floor() -
                  (_option.safeArea ? 1 : 0);
          _trackCount = min(_option.maxLines, availableTracks);
        } else {
          _trackCount =
              (constraints.maxHeight * _option.area / trackHeight).floor();

          /// 为字幕留出余量
          if (_option.safeArea && _option.area == 1.0) {
            _trackCount = _trackCount - 1;
          }
        }
        _trackCount = _trackCount.clamp(0, 9999).toInt();

        _trackYPositions.clear();
        for (int i = 0; i < _trackCount; i++) {
          _trackYPositions.add(i * trackHeight);
        }
        return ClipRect(
          child: IgnorePointer(
            child: Opacity(
              opacity: _option.opacity,
              child: Stack(
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      willChange: true,
                      painter: ScrollDanmakuPainter(
                        _scrollDanmakuItems,
                        _option.fontSize,
                        _option.fontWeight,
                        _option.fontFamily,
                        _option.emojiScale,
                        _option.showStroke,
                        _emojiCache.images,
                        repaint: _animationController,
                      ),
                      child: const SizedBox.expand(),
                    ),
                  ),
                  RepaintBoundary(
                    child: AnimatedBuilder(
                      animation: _staticAnimationController,
                      builder: (context, child) {
                        return CustomPaint(
                          painter: StaticDanmakuPainter(
                            _staticAnimationController.value,
                            _topDanmakuItems,
                            _bottomDanmakuItems,
                            _option.duration,
                            _option.fontSize,
                            _option.fontWeight,
                            _option.fontFamily,
                            _option.emojiScale,
                            _option.showStroke,
                            _danmakuHeight,
                            _running,
                            _tick,
                            _emojiCache.images,
                          ),
                          child: Container(),
                        );
                      },
                    ),
                  ),
                  if (_specialDanmakuItems.isNotEmpty)
                    RepaintBoundary(
                      child: AnimatedBuilder(
                        animation: _animationController, // 与滚动弹幕共用控制器
                        builder: (context, child) {
                          return CustomPaint(
                            painter: SpecialDanmakuPainter(
                              _animationController.value,
                              _specialDanmakuItems,
                              _option.fontSize,
                              _option.fontWeight,
                              _option.fontFamily,
                              _running,
                              _tick,
                            ),
                            child: Container(),
                          );
                        },
                      ),
                    ),
                  // The controller listener mounts this observer on demand.
                  // Otherwise its animation listener dirties the entire stack.
                  if (widget.captureController?.enabled == true)
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: DanmakuCapturePainter(
                            repaint: Listenable.merge([
                              _animationController,
                              widget.captureController!,
                            ]),
                            scrollItems: _scrollDanmakuItems,
                            topItems: _topDanmakuItems,
                            bottomItems: _bottomDanmakuItems,
                            specialItems: _specialDanmakuItems,
                            controller: widget.captureController,
                            tick: () => _tick,
                            fontSize: _option.fontSize,
                            fontWeight: _option.fontWeight,
                            fontFamily: _option.fontFamily,
                            emojiScale: _option.emojiScale,
                            showStroke: _option.showStroke,
                            opacity: _option.opacity,
                            emojiImageCache: _emojiCache.images,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
