import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/painting.dart' show PaintingBinding;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';

abstract final class IosScrollDiagFlags {
  static bool disableImages = false;
  static bool disableFade = false;
  static bool disableResize = false;
}

abstract final class FramePhaseProfiler {
  static int maxBeginUs = 0;
  static int maxBuildUs = 0;
  static int maxLayoutUs = 0;
  static int maxPaintUs = 0;
  static int maxCompositeUs = 0;
  static int maxSemanticsUs = 0;
  static int maxFinalizeUs = 0;
  static int maxPostUs = 0;
  static int maxDartTotalUs = 0;

  // Snapshot of the single worst Dart frame since last reset.
  static int _curBeginUs = 0;
  static int _curBuildUs = 0;
  static int _curLayoutUs = 0;
  static int _curPaintUs = 0;
  static int _curCompositeUs = 0;
  static int _curSemanticsUs = 0;
  static int _curFinalizeUs = 0;

  static int worstBeginUs = 0;
  static int worstBuildUs = 0;
  static int worstLayoutUs = 0;
  static int worstPaintUs = 0;
  static int worstCompositeUs = 0;
  static int worstSemanticsUs = 0;
  static int worstFinalizeUs = 0;
  static int worstPostUs = 0;

  static void recordBegin(int us) {
    _curBeginUs = us;
    if (us > maxBeginUs) maxBeginUs = us;
  }

  static void recordDrawPhases({
    required int buildUs,
    required int layoutUs,
    required int paintUs,
    required int compositeUs,
    required int semanticsUs,
    required int finalizeUs,
  }) {
    _curBuildUs = buildUs;
    _curLayoutUs = layoutUs;
    _curPaintUs = paintUs;
    _curCompositeUs = compositeUs;
    _curSemanticsUs = semanticsUs;
    _curFinalizeUs = finalizeUs;
    if (buildUs > maxBuildUs) maxBuildUs = buildUs;
    if (layoutUs > maxLayoutUs) maxLayoutUs = layoutUs;
    if (paintUs > maxPaintUs) maxPaintUs = paintUs;
    if (compositeUs > maxCompositeUs) maxCompositeUs = compositeUs;
    if (semanticsUs > maxSemanticsUs) maxSemanticsUs = semanticsUs;
    if (finalizeUs > maxFinalizeUs) maxFinalizeUs = finalizeUs;
  }

  static void recordPostAndTotal(int postUs, int drawTotalUs) {
    if (postUs > maxPostUs) maxPostUs = postUs;
    final total = _curBeginUs + drawTotalUs;
    if (total > maxDartTotalUs) {
      maxDartTotalUs = total;
      worstBeginUs = _curBeginUs;
      worstBuildUs = _curBuildUs;
      worstLayoutUs = _curLayoutUs;
      worstPaintUs = _curPaintUs;
      worstCompositeUs = _curCompositeUs;
      worstSemanticsUs = _curSemanticsUs;
      worstFinalizeUs = _curFinalizeUs;
      worstPostUs = postUs;
    }
  }

  static void reset() {
    maxBeginUs = 0;
    maxBuildUs = 0;
    maxLayoutUs = 0;
    maxPaintUs = 0;
    maxCompositeUs = 0;
    maxSemanticsUs = 0;
    maxFinalizeUs = 0;
    maxPostUs = 0;
    maxDartTotalUs = 0;
    worstBeginUs = 0;
    worstBuildUs = 0;
    worstLayoutUs = 0;
    worstPaintUs = 0;
    worstCompositeUs = 0;
    worstSemanticsUs = 0;
    worstFinalizeUs = 0;
    worstPostUs = 0;
  }
}

class _ClampingScrollBehavior extends MaterialScrollBehavior {
  const _ClampingScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics();
  }
}

class _DiagSnapshot {
  const _DiagSnapshot({
    this.fps = 0,
    this.frames = 0,
    this.jank11 = 0,
    this.jank20 = 0,
    this.uiAvgMs = 0,
    this.uiMaxMs = 0,
    this.gpuAvgMs = 0,
    this.gpuMaxMs = 0,
    this.vsyncAvgMs = 0,
    this.vsyncMaxMs = 0,
    this.dtAvgMs = 0,
    this.dtMaxMs = 0,
    this.screenMaxHz = 0,
    this.semEnabled = false,
    this.imgCount = 0,
    this.imgMb = 0,
    this.dartMaxMs = 0,
    this.maxBgnMs = 0,
    this.maxBldMs = 0,
    this.maxLayMs = 0,
    this.maxPntMs = 0,
    this.maxCmpMs = 0,
    this.maxSemMs = 0,
    this.maxFinMs = 0,
    this.maxPostMs = 0,
  });

  final double fps;
  final int frames;
  final int jank11;
  final int jank20;
  final double uiAvgMs;
  final double uiMaxMs;
  final double gpuAvgMs;
  final double gpuMaxMs;
  final double vsyncAvgMs;
  final double vsyncMaxMs;
  final double dtAvgMs;
  final double dtMaxMs;
  final int screenMaxHz;
  final bool semEnabled;
  final int imgCount;
  final double imgMb;
  final double dartMaxMs;
  final double maxBgnMs;
  final double maxBldMs;
  final double maxLayMs;
  final double maxPntMs;
  final double maxCmpMs;
  final double maxSemMs;
  final double maxFinMs;
  final double maxPostMs;
}

class IosScrollDiagOverlay extends StatefulWidget {
  const IosScrollDiagOverlay({
    super.key,
    required this.child,
  });

  final Widget child;

  @override
  State<IosScrollDiagOverlay> createState() => _IosScrollDiagOverlayState();
}

class _IosScrollDiagOverlayState extends State<IosScrollDiagOverlay> {
  static const _channel = MethodChannel('com.example.piliplus/scroll_diag');

  final ValueNotifier<_DiagSnapshot> _stats = ValueNotifier(
    const _DiagSnapshot(),
  );

  bool _expanded = true;
  bool _lock120 = false;
  bool _resampling = false;
  bool _clamping = false;
  bool _noImg = false;
  bool _noFade = false;
  bool _noResize = false;
  bool _showPerfOverlay = false;

  int _lastVsyncUs = 0;
  int _lastPublishMs = 0;

  int _totalFrames = 0;
  int _jank11 = 0;
  int _jank20 = 0;
  double _uiSumMs = 0;
  double _uiMaxMs = 0;
  double _gpuSumMs = 0;
  double _gpuMaxMs = 0;
  double _vsyncSumMs = 0;
  double _vsyncMaxMs = 0;
  double _dtSumMs = 0;
  int _dtCount = 0;
  double _dtMaxMs = 0;

  final List<double> _recentDtMs = <double>[];

  int _screenMaxHz = 120;

  @override
  void initState() {
    super.initState();
    if (Platform.isIOS) {
      SchedulerBinding.instance.addTimingsCallback(_onTimings);
      _refreshNativeInfo();
    }
  }

  @override
  void dispose() {
    if (Platform.isIOS) {
      SchedulerBinding.instance.removeTimingsCallback(_onTimings);
    }
    _stats.dispose();
    super.dispose();
  }

  Future<void> _refreshNativeInfo() async {
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>(
        'getDisplayInfo',
      );
      if (raw == null || !mounted) return;
      _screenMaxHz = (raw['maxHz'] as num?)?.toInt() ?? 120;
      _publishNow();
    } catch (_) {}
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      final uiMs = t.buildDuration.inMicroseconds / 1000.0;
      final gpuMs = t.rasterDuration.inMicroseconds / 1000.0;
      final vsyncMs = t.vsyncOverhead.inMicroseconds / 1000.0;
      final vsyncUs = t.timestampInMicroseconds(FramePhase.vsyncStart);

      _totalFrames++;
      _uiSumMs += uiMs;
      if (uiMs > _uiMaxMs) _uiMaxMs = uiMs;
      _gpuSumMs += gpuMs;
      if (gpuMs > _gpuMaxMs) _gpuMaxMs = gpuMs;
      _vsyncSumMs += vsyncMs;
      if (vsyncMs > _vsyncMaxMs) _vsyncMaxMs = vsyncMs;

      if (_lastVsyncUs > 0 && vsyncUs > _lastVsyncUs) {
        final dtMs = (vsyncUs - _lastVsyncUs) / 1000.0;
        if (dtMs > 0.5 && dtMs < 120.0) {
          _dtCount++;
          _dtSumMs += dtMs;
          if (dtMs > _dtMaxMs) _dtMaxMs = dtMs;
          if (dtMs > 11.5) _jank11++;
          if (dtMs > 20.0) _jank20++;
          _recentDtMs.add(dtMs);
          if (_recentDtMs.length > 60) {
            _recentDtMs.removeAt(0);
          }
        }
      }
      _lastVsyncUs = vsyncUs;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    if (nowMs - _lastPublishMs >= 500) {
      _lastPublishMs = nowMs;
      _publishNow();
    }
  }

  void _publishNow() {
    double fps = 0;
    if (_recentDtMs.isNotEmpty) {
      double sum = 0;
      for (final v in _recentDtMs) {
        sum += v;
      }
      final avg = sum / _recentDtMs.length;
      if (avg > 0) fps = 1000.0 / avg;
    }
    final cache = PaintingBinding.instance.imageCache;
    _stats.value = _DiagSnapshot(
      fps: fps,
      frames: _totalFrames,
      jank11: _jank11,
      jank20: _jank20,
      uiAvgMs: _totalFrames > 0 ? _uiSumMs / _totalFrames : 0,
      uiMaxMs: _uiMaxMs,
      gpuAvgMs: _totalFrames > 0 ? _gpuSumMs / _totalFrames : 0,
      gpuMaxMs: _gpuMaxMs,
      vsyncAvgMs: _totalFrames > 0 ? _vsyncSumMs / _totalFrames : 0,
      vsyncMaxMs: _vsyncMaxMs,
      dtAvgMs: _dtCount > 0 ? _dtSumMs / _dtCount : 0,
      dtMaxMs: _dtMaxMs,
      screenMaxHz: _screenMaxHz,
      semEnabled: SemanticsBinding.instance.semanticsEnabled,
      imgCount: cache.currentSize,
      imgMb: cache.currentSizeBytes / (1024 * 1024),
      dartMaxMs: FramePhaseProfiler.maxDartTotalUs / 1000.0,
      maxBgnMs: FramePhaseProfiler.maxBeginUs / 1000.0,
      maxBldMs: FramePhaseProfiler.maxBuildUs / 1000.0,
      maxLayMs: FramePhaseProfiler.maxLayoutUs / 1000.0,
      maxPntMs: FramePhaseProfiler.maxPaintUs / 1000.0,
      maxCmpMs: FramePhaseProfiler.maxCompositeUs / 1000.0,
      maxSemMs: FramePhaseProfiler.maxSemanticsUs / 1000.0,
      maxFinMs: FramePhaseProfiler.maxFinalizeUs / 1000.0,
      maxPostMs: FramePhaseProfiler.maxPostUs / 1000.0,
    );
  }

  void _resetCounters() {
    _totalFrames = 0;
    _jank11 = 0;
    _jank20 = 0;
    _uiSumMs = 0;
    _uiMaxMs = 0;
    _gpuSumMs = 0;
    _gpuMaxMs = 0;
    _vsyncSumMs = 0;
    _vsyncMaxMs = 0;
    _dtSumMs = 0;
    _dtCount = 0;
    _dtMaxMs = 0;
    _lastVsyncUs = 0;
    _recentDtMs.clear();
    FramePhaseProfiler.reset();
    unawaited(_channel.invokeMethod<void>('resetNativeMax'));
    _publishNow();
  }

  Future<void> _toggleLock120() async {
    final next = !_lock120;
    setState(() => _lock120 = next);
    try {
      await _channel.invokeMethod<void>('setHighRefreshLock', next);
    } catch (_) {}
    _resetCounters();
  }

  void _toggleResampling() {
    final next = !_resampling;
    GestureBinding.instance.resamplingEnabled = next;
    setState(() => _resampling = next);
    _resetCounters();
  }

  void _toggleClamping() {
    setState(() => _clamping = !_clamping);
    _resetCounters();
  }

  void _toggleNoImg() {
    final next = !_noImg;
    IosScrollDiagFlags.disableImages = next;
    setState(() => _noImg = next);
    _resetCounters();
  }

  void _toggleNoFade() {
    final next = !_noFade;
    IosScrollDiagFlags.disableFade = next;
    setState(() => _noFade = next);
    _resetCounters();
  }

  void _toggleNoResize() {
    final next = !_noResize;
    IosScrollDiagFlags.disableResize = next;
    setState(() => _noResize = next);
    _resetCounters();
  }

  void _togglePerfOverlay() {
    setState(() => _showPerfOverlay = !_showPerfOverlay);
  }

  Widget _chip(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF1E88E5) : const Color(0x44FFFFFF),
          borderRadius: const BorderRadius.all(Radius.circular(5)),
        ),
        child: Text(
          label,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontWeight: FontWeight.w600,
            decoration: TextDecoration.none,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!Platform.isIOS) return widget.child;

    Widget content = widget.child;
    if (_clamping) {
      content = ScrollConfiguration(
        behavior: const _ClampingScrollBehavior(),
        child: content,
      );
    }

    final topPadding = MediaQuery.paddingOf(context).top;

    return Stack(
      children: [
        content,
        if (_showPerfOverlay)
          Positioned(
            left: 0,
            right: 0,
            top: topPadding + 4,
            child: IgnorePointer(
              child: PerformanceOverlay.allEnabled(),
            ),
          ),
        Positioned(
          top: topPadding + 4,
          right: 8,
          child: RepaintBoundary(
            child: ValueListenableBuilder<_DiagSnapshot>(
              valueListenable: _stats,
              builder: (context, s, _) {
                final jankPct = s.frames > 0
                    ? (s.jank11 * 100.0 / s.frames)
                    : 0.0;
                return Container(
                  constraints: const BoxConstraints(maxWidth: 290),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xD9000000),
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: Text(
                          'FPS:${s.fps.toStringAsFixed(0)}/${s.screenMaxHz} '
                          'UI:${s.uiMaxMs.toStringAsFixed(1)} '
                          'Dart:${s.dartMaxMs.toStringAsFixed(1)} '
                          'GPU:${s.gpuMaxMs.toStringAsFixed(1)} '
                          '[${_expanded ? "-" : "+"}]',
                          style: const TextStyle(
                            color: Color(0xFF76FF03),
                            fontSize: 10,
                            fontFamily: 'Courier',
                            fontWeight: FontWeight.w600,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ),
                      if (_expanded) ...[
                        const SizedBox(height: 3),
                        Text(
                          'UI:${s.uiAvgMs.toStringAsFixed(1)}/${s.uiMaxMs.toStringAsFixed(1)} '
                          'dt:${s.dtAvgMs.toStringAsFixed(1)}/${s.dtMaxMs.toStringAsFixed(1)} '
                          'J:${s.jank11}/${s.frames}(${jankPct.toStringAsFixed(1)}%) >20:${s.jank20}\n'
                          'MAX Bgn:${s.maxBgnMs.toStringAsFixed(1)} '
                          'Bld:${s.maxBldMs.toStringAsFixed(1)} '
                          'Lay:${s.maxLayMs.toStringAsFixed(1)} '
                          'Pnt:${s.maxPntMs.toStringAsFixed(1)}\n'
                          'MAX Cmp:${s.maxCmpMs.toStringAsFixed(1)} '
                          'Sem:${s.maxSemMs.toStringAsFixed(1)} '
                          'Fin:${s.maxFinMs.toStringAsFixed(1)} '
                          'Pst:${s.maxPostMs.toStringAsFixed(1)}\n'
                          'SemOn:${s.semEnabled ? "Y" : "N"} '
                          'Img:${s.imgCount}(${s.imgMb.toStringAsFixed(1)}MB)',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            height: 1.28,
                            fontFamily: 'Courier',
                            decoration: TextDecoration.none,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            _chip('NoImg', _noImg, _toggleNoImg),
                            _chip('NoFade', _noFade, _toggleNoFade),
                            _chip('NoResize', _noResize, _toggleNoResize),
                            _chip('120Hz', _lock120, _toggleLock120),
                            _chip('Resample', _resampling, _toggleResampling),
                            _chip('Clamping', _clamping, _toggleClamping),
                            _chip('Graph', _showPerfOverlay, _togglePerfOverlay),
                            _chip('Reset', false, _resetCounters),
                          ],
                        ),
                      ],
                    ],
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }
}
