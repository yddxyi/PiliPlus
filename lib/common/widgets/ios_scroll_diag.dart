import 'dart:async';
import 'dart:ffi' as ffi;
import 'dart:io' show Platform;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/painting.dart' show PaintingBinding, TextPainter;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/semantics.dart' show SemanticsBinding;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

typedef _ClockGettimeNsecNative = ffi.Uint64 Function(ffi.Int32);
typedef _ClockGettimeNsecDart = int Function(int);

abstract final class IosScrollDiagFlags {
  static bool disableImages = false;
  static bool disableFade = false;
  static bool disableResize = false;
  static String? overrideFontFamily;
  static List<String>? overrideFontFallback;
}

abstract final class FramePhaseProfiler {
  static int _threadCpuClockId = -1;
  static _ClockGettimeNsecDart? _clockFn;
  static bool _clockInitAttempted = false;

  static void initThreadCpuClock(int clockId) {
    _threadCpuClockId = clockId;
    if (_clockInitAttempted) return;
    _clockInitAttempted = true;
    try {
      _clockFn = ffi.DynamicLibrary.process()
          .lookupFunction<_ClockGettimeNsecNative, _ClockGettimeNsecDart>(
            'clock_gettime_nsec_np',
          );
    } catch (_) {
      _clockFn = null;
    }
  }

  static int threadCpuNs() {
    final fn = _clockFn;
    if (fn == null || _threadCpuClockId < 0) return 0;
    return fn(_threadCpuClockId);
  }

  static int maxBeginUs = 0;
  static int maxBuildUs = 0;
  static int maxLayoutUs = 0;
  static int maxPaintUs = 0;
  static int maxCompositeUs = 0;
  static int maxSemanticsUs = 0;
  static int maxFinalizeUs = 0;
  static int maxPostUs = 0;
  static int maxDartTotalUs = 0;

  // Breakdown of the single worst flushLayout() frame since last reset.
  static int worstLayWallUs = 0;
  static int worstLayCpuUs = 0;
  static int worstChBuildUs = 0;
  static int worstChBuildCount = 0;
  static int worstChRemoveUs = 0;
  static int worstChRemoveCount = 0;
  static int worstTxtCreateUs = 0;
  static int worstTxtLayoutUs = 0;
  static int worstTxtCount = 0;
  static int worstOtherLayUs = 0;

  static int _curBeginUs = 0;

  static void recordBegin(int us) {
    _curBeginUs = us;
    if (us > maxBeginUs) maxBeginUs = us;
  }

  static void recordDrawPhases({
    required int buildUs,
    required int layoutUs,
    required int layoutCpuUs,
    required int chBuildUs,
    required int chBuildCount,
    required int chRemoveUs,
    required int chRemoveCount,
    required int txtCreateUs,
    required int txtLayoutUs,
    required int txtCount,
    required int paintUs,
    required int compositeUs,
    required int semanticsUs,
    required int finalizeUs,
  }) {
    if (buildUs > maxBuildUs) maxBuildUs = buildUs;
    if (layoutUs > maxLayoutUs) {
      maxLayoutUs = layoutUs;
      worstLayWallUs = layoutUs;
      worstLayCpuUs = layoutCpuUs;
      worstChBuildUs = chBuildUs;
      worstChBuildCount = chBuildCount;
      worstChRemoveUs = chRemoveUs;
      worstChRemoveCount = chRemoveCount;
      worstTxtCreateUs = txtCreateUs;
      worstTxtLayoutUs = txtLayoutUs;
      worstTxtCount = txtCount;
      final oth = layoutUs - chBuildUs - chRemoveUs - txtCreateUs - txtLayoutUs;
      worstOtherLayUs = oth > 0 ? oth : 0;
    }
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
    worstLayWallUs = 0;
    worstLayCpuUs = 0;
    worstChBuildUs = 0;
    worstChBuildCount = 0;
    worstChRemoveUs = 0;
    worstChRemoveCount = 0;
    worstTxtCreateUs = 0;
    worstTxtLayoutUs = 0;
    worstTxtCount = 0;
    worstOtherLayUs = 0;
  }
}

class _ClampingScrollBehavior extends MaterialScrollBehavior {
  const _ClampingScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics();
  }
}

typedef _FontPreset = ({String label, String? family, List<String>? fallback});

const List<_FontPreset> _kFontPresets = [
  (label: 'Def', family: null, fallback: null),
  (label: 'SFUI', family: '.AppleSystemUIFont', fallback: null),
  (label: 'PFSC', family: 'PingFang SC', fallback: null),
  (label: 'Heiti', family: 'Heiti SC', fallback: null),
  (label: 'Hira', family: 'Hiragino Sans', fallback: null),
  (label: 'Helv', family: 'Helvetica', fallback: null),
];

class _DiagSnapshot {
  const _DiagSnapshot({
    this.fps = 0,
    this.frames = 0,
    this.jank11 = 0,
    this.jank20 = 0,
    this.uiAvgMs = 0,
    this.uiMaxMs = 0,
    this.gpuMaxMs = 0,
    this.dtAvgMs = 0,
    this.dtMaxMs = 0,
    this.screenMaxHz = 0,
    this.semEnabled = false,
    this.imgCount = 0,
    this.imgMb = 0,
    this.dartMaxMs = 0,
    this.maxBldMs = 0,
    this.maxLayMs = 0,
    this.maxPntMs = 0,
    this.wLayWallMs = 0,
    this.wLayCpuMs = 0,
    this.wChBMs = 0,
    this.wChBN = 0,
    this.wChRMs = 0,
    this.wChRN = 0,
    this.wTxtCMs = 0,
    this.wTxtLMs = 0,
    this.wTxtN = 0,
    this.wOthMs = 0,
  });

  final double fps;
  final int frames;
  final int jank11;
  final int jank20;
  final double uiAvgMs;
  final double uiMaxMs;
  final double gpuMaxMs;
  final double dtAvgMs;
  final double dtMaxMs;
  final int screenMaxHz;
  final bool semEnabled;
  final int imgCount;
  final double imgMb;
  final double dartMaxMs;
  final double maxBldMs;
  final double maxLayMs;
  final double maxPntMs;
  final double wLayWallMs;
  final double wLayCpuMs;
  final double wChBMs;
  final int wChBN;
  final double wChRMs;
  final int wChRN;
  final double wTxtCMs;
  final double wTxtLMs;
  final int wTxtN;
  final double wOthMs;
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
  bool _showPerfOverlay = false;
  int _fontPresetIdx = 0;
  int _benchRunCount = 0;
  String? _benchResult;

  int _lastVsyncUs = 0;
  int _lastPublishMs = 0;

  int _totalFrames = 0;
  int _jank11 = 0;
  int _jank20 = 0;
  double _uiSumMs = 0;
  double _uiMaxMs = 0;
  double _gpuMaxMs = 0;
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
      final clockId = (raw['threadCpuClockId'] as num?)?.toInt() ?? -1;
      if (clockId >= 0) {
        FramePhaseProfiler.initThreadCpuClock(clockId);
      }
      _publishNow();
    } catch (_) {}
  }

  void _onTimings(List<FrameTiming> timings) {
    for (final t in timings) {
      final uiMs = t.buildDuration.inMicroseconds / 1000.0;
      final gpuMs = t.rasterDuration.inMicroseconds / 1000.0;
      final vsyncUs = t.timestampInMicroseconds(FramePhase.vsyncStart);

      _totalFrames++;
      _uiSumMs += uiMs;
      if (uiMs > _uiMaxMs) _uiMaxMs = uiMs;
      if (gpuMs > _gpuMaxMs) _gpuMaxMs = gpuMs;

      if (_lastVsyncUs > 0 && vsyncUs > _lastVsyncUs) {
        final dtMs = (vsyncUs - _lastVsyncUs) / 1000.0;
        if (dtMs > 0.5 && dtMs < 150.0) {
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
      gpuMaxMs: _gpuMaxMs,
      dtAvgMs: _dtCount > 0 ? _dtSumMs / _dtCount : 0,
      dtMaxMs: _dtMaxMs,
      screenMaxHz: _screenMaxHz,
      semEnabled: SemanticsBinding.instance.semanticsEnabled,
      imgCount: cache.currentSize,
      imgMb: cache.currentSizeBytes / (1024 * 1024),
      dartMaxMs: FramePhaseProfiler.maxDartTotalUs / 1000.0,
      maxBldMs: FramePhaseProfiler.maxBuildUs / 1000.0,
      maxLayMs: FramePhaseProfiler.maxLayoutUs / 1000.0,
      maxPntMs: FramePhaseProfiler.maxPaintUs / 1000.0,
      wLayWallMs: FramePhaseProfiler.worstLayWallUs / 1000.0,
      wLayCpuMs: FramePhaseProfiler.worstLayCpuUs >= 0
          ? FramePhaseProfiler.worstLayCpuUs / 1000.0
          : -1,
      wChBMs: FramePhaseProfiler.worstChBuildUs / 1000.0,
      wChBN: FramePhaseProfiler.worstChBuildCount,
      wChRMs: FramePhaseProfiler.worstChRemoveUs / 1000.0,
      wChRN: FramePhaseProfiler.worstChRemoveCount,
      wTxtCMs: FramePhaseProfiler.worstTxtCreateUs / 1000.0,
      wTxtLMs: FramePhaseProfiler.worstTxtLayoutUs / 1000.0,
      wTxtN: FramePhaseProfiler.worstTxtCount,
      wOthMs: FramePhaseProfiler.worstOtherLayUs / 1000.0,
    );
  }

  void _resetCounters() {
    _totalFrames = 0;
    _jank11 = 0;
    _jank20 = 0;
    _uiSumMs = 0;
    _uiMaxMs = 0;
    _gpuMaxMs = 0;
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

  void _cycleFont() {
    final nextIdx = (_fontPresetIdx + 1) % _kFontPresets.length;
    final preset = _kFontPresets[nextIdx];
    IosScrollDiagFlags.overrideFontFamily = preset.family;
    IosScrollDiagFlags.overrideFontFallback = preset.fallback;
    setState(() => _fontPresetIdx = nextIdx);
    Get.updateMyAppTheme();
    _resetCounters();
  }

  Future<void> _runBench() async {
    _benchRunCount++;
    final runId = _benchRunCount;
    final baseStyle =
        Theme.of(context).textTheme.bodyMedium ?? const TextStyle(fontSize: 14);
    final zhSamples = List<String>.generate(
      20,
      (i) => 'R${runId}_$i 靠爹上位逼疯欧盟，装修风格指南中古风详解与高性能测试视频！',
    );
    final ascSamples = List<String>.generate(
      20,
      (i) => 'R${runId}_$i High performance Flutter text layout benchmark sample!',
    );

    String measureDart(String label, TextStyle style, List<String> samples) {
      final sw = Stopwatch()..start();
      final c0 = FramePhaseProfiler.threadCpuNs();
      for (final s in samples) {
        final tp = TextPainter(
          text: TextSpan(text: s, style: style),
          textDirection: TextDirection.ltr,
          maxLines: 2,
          ellipsis: '...',
        )..layout(maxWidth: 180);
        tp.dispose();
      }
      final c1 = FramePhaseProfiler.threadCpuNs();
      sw.stop();
      final wMs = sw.elapsedMicroseconds / 1000.0;
      final cMs = c1 >= c0 ? (c1 - c0) / 1e6 : -1.0;
      return '$label:${wMs.toStringAsFixed(1)}/${cMs.toStringAsFixed(1)}';
    }

    final dDef = measureDart('Def', baseStyle, zhSamples);
    final dSf = measureDart(
      'SF',
      baseStyle.copyWith(fontFamily: '.AppleSystemUIFont'),
      zhSamples,
    );
    final dPf = measureDart(
      'PF',
      baseStyle.copyWith(fontFamily: 'PingFang SC'),
      zhSamples,
    );
    final dHt = measureDart(
      'HT',
      baseStyle.copyWith(fontFamily: 'Heiti SC'),
      zhSamples,
    );
    final dHr = measureDart(
      'HR',
      baseStyle.copyWith(fontFamily: 'Hiragino Sans'),
      zhSamples,
    );
    final dAsc = measureDart('ASC', baseStyle, ascSamples);

    String nativeStr = '';
    try {
      nativeStr =
          await _channel.invokeMethod<String>('benchCoreText') ?? '';
    } catch (e) {
      nativeStr = 'CT err:$e';
    }

    if (!mounted) return;
    setState(() {
      _benchResult =
          'TP20(w/c) $dDef $dSf $dPf\n'
          'TP20(w/c) $dHt $dHr $dAsc\n'
          '$nativeStr';
    });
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
    final fontLabel = _kFontPresets[_fontPresetIdx].label;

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
          right: 6,
          child: RepaintBoundary(
            child: ValueListenableBuilder<_DiagSnapshot>(
              valueListenable: _stats,
              builder: (context, s, _) {
                final jankPct = s.frames > 0
                    ? (s.jank11 * 100.0 / s.frames)
                    : 0.0;
                return Container(
                  constraints: const BoxConstraints(maxWidth: 325),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xE0000000),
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
                          'Lay:${s.maxLayMs.toStringAsFixed(1)} '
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
                          'J:${s.jank11}/${s.frames}(${jankPct.toStringAsFixed(1)}%) >20:${s.jank20} '
                          'Bld:${s.maxBldMs.toStringAsFixed(1)} Pnt:${s.maxPntMs.toStringAsFixed(1)}\n'
                          'W-Lay:${s.wLayWallMs.toStringAsFixed(1)} '
                          'CPU:${s.wLayCpuMs.toStringAsFixed(1)}\n'
                          'ChB:${s.wChBMs.toStringAsFixed(1)}(${s.wChBN}) '
                          'ChR:${s.wChRMs.toStringAsFixed(1)}(${s.wChRN})\n'
                          'TxtC:${s.wTxtCMs.toStringAsFixed(1)} '
                          'TxtL:${s.wTxtLMs.toStringAsFixed(1)}(${s.wTxtN}) '
                          'Oth:${s.wOthMs.toStringAsFixed(1)}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            height: 1.28,
                            fontFamily: 'Courier',
                            decoration: TextDecoration.none,
                          ),
                        ),
                        if (_benchResult != null) ...[
                          const SizedBox(height: 3),
                          Text(
                            _benchResult!,
                            style: const TextStyle(
                              color: Color(0xFFFFD54F),
                              fontSize: 9,
                              height: 1.25,
                              fontFamily: 'Courier',
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ],
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            _chip(
                              'Font:$fontLabel',
                              _fontPresetIdx != 0,
                              _cycleFont,
                            ),
                            _chip('Bench', _benchResult != null, _runBench),
                            _chip('NoImg', _noImg, _toggleNoImg),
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
