/// Ambient Mode: a quiet full-screen view for the currently playing track.
///
/// Shows the time, the cover with a ring of sound around it, the title and
/// artist, and the line being sung (word by word when timings exist), all over
/// the cover's own colours. It creeps slowly so nothing burns in and leaves on
/// a tap, any key, or Escape.
///
/// Inspired by Appy Music's Ambient Mode; implemented independently for
/// Spotilark's provider tree.
library;

import 'dart:async';
import 'dart:io' show Platform;
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:audio_service/audio_service.dart' show MediaItem;
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../library/presentation/widgets/album_art.dart';
import '../../../lyrics/lrc_parser.dart';
import '../../../lyrics/lyrics_providers.dart';
import '../../../playback/data/playback_providers.dart';

/// Whether Ambient Mode is open. Lives above the Navigator in PlayerShell so
/// the player, the track sheet and Settings can all start it.
final ambientModeOpenProvider = NotifierProvider<AmbientModeController, bool>(
  AmbientModeController.new,
);

class AmbientModeController extends Notifier<bool> {
  @override
  bool build() => false;

  void open() => state = true;
  void close() => state = false;
  void toggle() => state = !state;
}

/// Full-screen Ambient Mode overlay for [item].
class AmbientMode extends ConsumerStatefulWidget {
  const AmbientMode({
    super.key,
    required this.item,
    required this.albumId,
    required this.artUrl,
    required this.artFallbackUrl,
    required this.coverColor,
    required this.onExit,
  });

  final MediaItem item;
  final int? albumId;
  final String? artUrl;
  final String? artFallbackUrl;

  /// Dominant colour of the cover, or null when the cover has no usable color.
  final Color? coverColor;

  final VoidCallback onExit;

  @override
  ConsumerState<AmbientMode> createState() => _AmbientModeState();
}

class _AmbientModeState extends ConsumerState<AmbientMode>
    with TickerProviderStateMixin {
  /// One slow back-and-forth drift over 90 s keeps static pixels from burning
  /// in. It only runs while a track is playing and motion is allowed.
  late final AnimationController _drift;

  /// Drives the ring's travelling pulse. 20 s is exactly 40 beats at the
  /// painter's 0.52 s beat period, so the repeat is seamless.
  late final AnimationController _pulse;

  Timer? _clockTimer;
  DateTime _now = DateTime.now();
  bool _reduceMotion = false;

  bool get _isMobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  @override
  void initState() {
    super.initState();
    _drift = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 90),
    );
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
    );
    _scheduleClock();
    _enterImmersive();
    _syncMotion(ref.read(isPlayingProvider));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.disableAnimationsOf(context);
    if (reduce != _reduceMotion) {
      _reduceMotion = reduce;
      _syncMotion(ref.read(isPlayingProvider));
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _drift.dispose();
    _pulse.dispose();
    _exitImmersive();
    super.dispose();
  }

  void _enterImmersive() {
    if (!_isMobile) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle.light);
  }

  void _exitImmersive() {
    if (!_isMobile) return;
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  }

  void _syncMotion(bool playing) {
    final run = playing && !_reduceMotion;
    if (run) {
      if (!_pulse.isAnimating) _pulse.repeat();
      if (!_drift.isAnimating) _drift.repeat(reverse: true);
    } else {
      if (_pulse.isAnimating) _pulse.stop();
      if (_drift.isAnimating) _drift.stop();
    }
  }

  /// Aligns the clock tick to the next wall-clock minute.
  void _scheduleClock() {
    _clockTimer?.cancel();
    final now = DateTime.now();
    final nextMinute = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      now.minute + 1,
    );
    _clockTimer = Timer(
      nextMinute.difference(now) + const Duration(milliseconds: 50),
      () {
        if (!mounted) return;
        setState(() => _now = DateTime.now());
        _scheduleClock();
      },
    );
  }

  String _clockLabel(BuildContext context) {
    final raw = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(_now),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    // Like Appy's quiet screen, drop the AM/PM suffix for a cleaner clock.
    return raw.replaceAll(
      RegExp(r'[\s\u00a0\u202f]?[ap]\.?m\.?$', caseSensitive: false),
      '',
    );
  }

  bool get _hasArt =>
      (widget.artUrl != null && widget.artUrl!.isNotEmpty) ||
      (widget.albumId != null && widget.albumId! > 0);

  @override
  Widget build(BuildContext context) {
    ref.listen<bool>(isPlayingProvider, (_, playing) => _syncMotion(playing));
    final isPlaying = ref.watch(isPlayingProvider);
    final position = ref.watch(positionTickerProvider).value ?? Duration.zero;
    final doc = ref.watch(lyricsForTrackProvider(widget.item.id)).value;
    final theme = Theme.of(context);
    final accent =
        widget.coverColor ??
        theme.extension<SpotilarkPalette>()?.accent ??
        const Color(0xFF9E8CFF);
    final tint = _litTint(accent);
    final moving = isPlaying && !_reduceMotion;

    final lines = doc != null && doc.isSynced ? doc.lines : const <LrcLine>[];
    final at = lines.isEmpty
        ? -1
        : LrcParser.activeIndexFor(lines, position.inMilliseconds + 120);
    final currentLine = at >= 0 && at < lines.length ? lines[at] : null;
    String? nextText;
    for (var i = at + 1; i < lines.length; i++) {
      final text = lines[i].text.trim();
      if (text.isNotEmpty) {
        nextText = text;
        break;
      }
    }

    final clock = _clockLabel(context);
    final title = widget.item.title.trim();
    final artist = (widget.item.artist ?? '').trim();

    return Semantics(
      button: true,
      label: 'Exit Ambient Mode',
      child: Focus(
        autofocus: true,
        onKeyEvent: (node, event) {
          if (event is KeyDownEvent) {
            widget.onExit();
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onExit,
          child: MouseRegion(
            cursor: _isMobile ? MouseCursor.defer : SystemMouseCursors.none,
            child: ColoredBox(
              color: Colors.black,
              child: TweenAnimationBuilder<double>(
                tween: Tween(begin: 0, end: 1),
                duration: const Duration(milliseconds: 650),
                curve: Curves.easeOut,
                builder: (context, opacity, child) =>
                    Opacity(opacity: opacity, child: child),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final h = constraints.maxHeight;
                    final w = constraints.maxWidth;
                    final cover = math.min(h * 0.32, w * 0.60).clamp(
                      110.0,
                      300.0,
                    );
                    final clockSize = (h * 0.13).clamp(56.0, 150.0);

                    final content = Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          clock,
                          style: TextStyle(
                            fontSize: clockSize,
                            height: 1.0,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.90),
                            fontFeatures: const [
                              ui.FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        _LiveCover(
                          albumId: widget.albumId,
                          artUrl: widget.artUrl,
                          artFallbackUrl: widget.artFallbackUrl,
                          size: cover,
                          tint: tint,
                          pulse: _pulse,
                          active: moving,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 22,
                            height: 1.25,
                            fontWeight: FontWeight.w600,
                            color: Colors.white.withValues(alpha: 0.88),
                          ),
                        ),
                        if (artist.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            artist,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 16,
                              height: 1.3,
                              color: Colors.white.withValues(alpha: 0.55),
                            ),
                          ),
                        ],
                        const SizedBox(height: 18),
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 74),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (currentLine != null)
                                AnimatedSwitcher(
                                  duration: const Duration(milliseconds: 240),
                                  child: Text.rich(
                                    key: ValueKey(currentLine.timeMs),
                                    TextSpan(
                                      children: _lyricSpans(
                                        currentLine,
                                        position.inMilliseconds + 120,
                                      ),
                                    ),
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 24,
                                      height: 1.35,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.white.withValues(
                                        alpha: 0.92,
                                      ),
                                    ),
                                  ),
                                ),
                              if (nextText != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 5),
                                  child: Text(
                                    nextText,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      fontSize: 17,
                                      height: 1.35,
                                      fontWeight: FontWeight.w500,
                                      color: Colors.white.withValues(
                                        alpha: 0.35,
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );

                    final padded = Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 34,
                        vertical: 24,
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: math.min(w - 68, 720),
                        ),
                        child: content,
                      ),
                    );

                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        const ColoredBox(color: Colors.black),
                        if (_hasArt)
                          IgnorePointer(
                            child: ImageFiltered(
                              imageFilter: ui.ImageFilter.blur(
                                sigmaX: 70,
                                sigmaY: 70,
                              ),
                              child: Transform.scale(
                                scale: 1.3,
                                child: Opacity(
                                  opacity: 0.30,
                                  child: AlbumArt(
                                    albumId: widget.albumId,
                                    imageUrl: widget.artUrl,
                                    imageFallbackUrl: widget.artFallbackUrl,
                                    size: math.max(w, h),
                                    borderRadius: BorderRadius.zero,
                                    brandedPlaceholder: false,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        IgnorePointer(
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              gradient: RadialGradient(
                                center: const Alignment(0, -0.15),
                                radius: 0.95,
                                colors: [
                                  accent.withValues(alpha: 0.20),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                        SingleChildScrollView(
                          physics: const NeverScrollableScrollPhysics(),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minHeight: h),
                            child: Center(
                              child: AnimatedBuilder(
                                animation: _drift,
                                builder: (context, child) {
                                  final v = _drift.value * 2 - 1;
                                  final dx = _reduceMotion ? 0.0 : v * 10.0;
                                  final dy = _reduceMotion ? 0.0 : -v * 14.0;
                                  return Transform.translate(
                                    offset: Offset(dx, dy),
                                    child: child,
                                  );
                                },
                                child: padded,
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The cover with the sound ring around it and the beat-scaled cover.
class _LiveCover extends StatelessWidget {
  const _LiveCover({
    required this.albumId,
    required this.artUrl,
    required this.artFallbackUrl,
    required this.size,
    required this.tint,
    required this.pulse,
    required this.active,
  });

  final int? albumId;
  final String? artUrl;
  final String? artFallbackUrl;
  final double size;
  final Color tint;
  final Animation<double> pulse;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final reach = (size * 0.20).clamp(24.0, 56.0);
    final ringSide = size + reach * 2;
    return SizedBox(
      width: ringSide,
      height: ringSide,
      child: AnimatedBuilder(
        animation: pulse,
        builder: (context, _) {
          final phase = pulse.value * 20.0;
          const beatPeriod = 0.52;
          final beat = math.exp(
            -((phase / beatPeriod) % 1.0) * 3.2,
          );
          final scale = 1 + (active ? 0.035 * beat : 0.0);
          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: CustomPaint(
                  painter: _AmbientRingPainter(
                    phase: phase,
                    tint: tint,
                    active: active,
                    reach: reach,
                  ),
                ),
              ),
              Transform.scale(
                scale: scale,
                child: SizedBox(
                  width: size,
                  height: size,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(18),
                    child: AlbumArt(
                      albumId: albumId,
                      imageUrl: artUrl,
                      imageFallbackUrl: artFallbackUrl,
                      size: size,
                      borderRadius: BorderRadius.circular(18),
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AmbientRingPainter extends CustomPainter {
  _AmbientRingPainter({
    required this.phase,
    required this.tint,
    required this.active,
    required this.reach,
  });

  final double phase;
  final Color tint;
  final bool active;
  final double reach;

  static const int _bars = 96;
  static const double _beatPeriod = 0.52;
  static const double _trailSec = 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.shortestSide - reach * 2;
    if (side <= 0) return;
    final rect = Rect.fromLTWH(reach, reach, side, side);
    final radius = math.min(18.0, side * 0.12);
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(radius)));
    final iterator = path.computeMetrics().iterator;
    if (!iterator.moveNext()) return;
    final metric = iterator.current;
    final total = metric.length;
    if (total <= 0) return;
    // The path starts at the rounded top-left corner; shift sampling so bar 0
    // sits at the middle of the top edge, matching Appy's ring.
    final origin = math.max(0.0, side / 2 - radius);
    final maxLen = math.max(4.0, reach - 10);
    final baseThick = math.max(2.6, side / 95.0);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    for (var i = 0; i < _bars; i++) {
      final frac = (i + 0.5) / _bars;
      final distance = (origin + frac * total) % total;
      final tangent = metric.getTangentForOffset(distance);
      if (tangent == null) continue;
      final p = tangent.position;
      var nx = tangent.vector.dy;
      var ny = -tangent.vector.dx;
      final norm = math.sqrt(nx * nx + ny * ny);
      if (norm <= 0) continue;
      nx /= norm;
      ny /= norm;

      final down = ((p.dy - reach) / side).clamp(0.0, 1.0);
      double level = 0;
      if (active) {
        final at =
            ((phase / _beatPeriod - down * _trailSec / _beatPeriod) % 1.0 +
                1.0) %
            1.0;
        final packet = math.exp(-at * 2.9);
        final shimmer = 0.72 + 0.28 * math.sin(phase * 2.1 + frac * 26.0);
        level = (packet * shimmer).clamp(0.0, 1.0);
      }
      final length =
          (0.10 + level * level * (1 - 0.30 * down)) *
          maxLen *
          (active ? 1.0 : 0.35);
      final end = Offset(p.dx + nx * length, p.dy + ny * length);

      // Wide faint glow under the crisp bar.
      paint
        ..color = tint.withValues(alpha: active ? 0.08 + 0.20 * level : 0.06)
        ..strokeWidth = baseThick * 3;
      canvas.drawLine(p, end, paint);
      paint
        ..color = tint.withValues(alpha: active ? 0.32 + 0.62 * level : 0.28)
        ..strokeWidth = baseThick;
      canvas.drawLine(p, end, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _AmbientRingPainter oldDelegate) =>
      oldDelegate.phase != phase ||
      oldDelegate.tint != tint ||
      oldDelegate.active != active ||
      oldDelegate.reach != reach;
}

/// A cover's dominant colour brightened into a glow colour for black.
Color _litTint(Color color) {
  final hsl = HSLColor.fromColor(color);
  final saturation = hsl.saturation < 0.12 ? 0.0 : hsl.saturation.clamp(0.0, 0.9);
  return hsl.withSaturation(saturation).withLightness(0.72).toColor();
}

/// Builds the current line's spans, lighting each word as it is sung when
/// word timings exist (Enhanced LRC / TTML); plain text otherwise.
List<InlineSpan> _lyricSpans(LrcLine line, int positionMs) {
  final words = line.words;
  if (words.isEmpty) {
    return [TextSpan(text: line.text.trim())];
  }
  final spans = <InlineSpan>[];
  for (var i = 0; i < words.length; i++) {
    final w = words[i];
    final double share;
    if (positionMs >= w.endMs) {
      share = 1.0;
    } else if (positionMs <= w.timeMs) {
      share = 0.0;
    } else {
      final span = w.endMs - w.timeMs;
      share = span <= 0 ? 1.0 : (positionMs - w.timeMs) / span;
    }
    spans.add(
      TextSpan(
        text: i < words.length - 1 ? '${w.text} ' : w.text,
        style: TextStyle(
          color: Colors.white.withValues(alpha: 0.34 + 0.60 * share),
        ),
      ),
    );
  }
  return spans;
}
