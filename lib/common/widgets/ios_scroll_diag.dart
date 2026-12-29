import 'dart:async';
import 'dart:io' show Platform;
import 'dart:ui' show FramePhase, FrameTiming;

import 'package:flutter/gestures.dart' show GestureBinding;
import 'package:flutter/scheduler.dart' show SchedulerBinding;
import 'package:flutter/services.dart' show MethodChannel;
import 'package:material_ui/material_ui.dart';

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
    this.lowPower = false,
    this.thermal = 0,
    this.dlHz = 0,
    this.dlTargetHz = 0,
    this.dlMaxMs = 0,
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
  final bool lowPower;
  final int thermal;
  final int dlHz;
  final int dlTargetHz;
  final double dlMaxMs;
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

  // Rolling recent active-scroll frame intervals for live FPS readout.
  final List<double> _recentDtMs = <double>[];

  int _screenMaxHz = 0;
  bool _lowPower = false;
  int _thermal = 0;
  int _dlHz = 0;
  int _dlTargetHz = 0;
  double _dlMaxMs = 0;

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
      _screenMaxHz = (raw['maxHz'] as num?)?.toInt() ?? 0;
      _lowPower = (raw['lowPower'] as bool?) ?? false;
      _thermal = (raw['thermal'] as num?)?.toInt() ?? 0;
      _dlHz = (raw['dlHz'] as num?)?.toInt() ?? 0;
      _dlTargetHz = (raw['dlTargetHz'] as num?)?.toInt() ?? 0;
      _dlMaxMs = (raw['dlMaxMs'] as num?)?.toDouble() ?? 0;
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
        // Ignore idle gaps between separate scroll gestures (> 120ms).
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
      unawaited(_refreshNativeInfo());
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
      lowPower: _lowPower,
      thermal: _thermal,
      dlHz: _dlHz,
      dlTargetHz: _dlTargetHz,
      dlMaxMs: _dlMaxMs,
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
    _dlMaxMs = 0;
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
    await _refreshNativeInfo();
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

  void _togglePerfOverlay() {
    setState(() => _showPerfOverlay = !_showPerfOverlay);
  }

  Widget _chip(String label, bool active, VoidCallback onTap) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF1E88E5) : const Color(0x44FFFFFF),
          borderRadius: const BorderRadius.all(Radius.circular(6)),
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
                  constraints: const BoxConstraints(maxWidth: 270),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 5,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xCC000000),
                    borderRadius: BorderRadius.all(Radius.circular(8)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      GestureDetector(
                        onTap: () => setState(() => _expanded = !_expanded),
                        child: Text(
                          'FPS:${s.fps.toStringAsFixed(0)}/${s.screenMaxHz}Hz '
                          'UI:${s.uiMaxMs.toStringAsFixed(1)} '
                          'GPU:${s.gpuMaxMs.toStringAsFixed(1)} '
                          'dt:${s.dtMaxMs.toStringAsFixed(1)}ms '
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
                          'UI avg/max: ${s.uiAvgMs.toStringAsFixed(1)}/${s.uiMaxMs.toStringAsFixed(1)}ms | '
                          'GPU: ${s.gpuAvgMs.toStringAsFixed(1)}/${s.gpuMaxMs.toStringAsFixed(1)}ms\n'
                          'dt avg/max: ${s.dtAvgMs.toStringAsFixed(1)}/${s.dtMaxMs.toStringAsFixed(1)}ms | '
                          'vsync: ${s.vsyncAvgMs.toStringAsFixed(1)}/${s.vsyncMaxMs.toStringAsFixed(1)}ms\n'
                          'Jank(>11.5ms): ${s.jank11}/${s.frames} (${jankPct.toStringAsFixed(1)}%) '
                          '>20ms:${s.jank20}\n'
                          'LP:${s.lowPower ? "Y" : "N"} Th:${s.thermal} '
                          'DL:${s.dlHz}Hz(tgt:${s.dlTargetHz} max:${s.dlMaxMs.toStringAsFixed(1)}ms)',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            height: 1.25,
                            fontFamily: 'Courier',
                            decoration: TextDecoration.none,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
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
