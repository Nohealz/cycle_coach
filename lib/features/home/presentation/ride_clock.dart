import 'dart:math' as math;

import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

typedef _Slice = ({PlaylistKind kind, Duration time, Color color});

/// A single pass through the planned music, independent of playback and repeat.
class RideClock extends ConsumerStatefulWidget {
  const RideClock(this.ride, {super.key});
  final Ride ride;

  @override
  ConsumerState<RideClock> createState() => _RideClockState();
}

class _RideClockState extends ConsumerState<RideClock> {
  PlaylistKind? selected;

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(preferencesProvider);
    final slices = <_Slice>[];
    var shown = Duration.zero;
    var omitted = false;
    for (final kind in PlaylistKind.values) {
      final time = Ride.totalTime(widget.ride.sections[kind]!);
      if (time <= Duration.zero) continue;
      if (kind != PlaylistKind.workout && time > const Duration(minutes: 40)) {
        omitted = true;
        continue;
      }
      slices.add((kind: kind, time: time, color: sectionColor(kind, prefs)));
      shown += time;
    }
    if (slices.isEmpty) return const SizedBox.shrink();

    final focus = slices.where((s) => s.kind == selected).firstOrNull;
    final short = shown < const Duration(minutes: 1);
    final value = short ? shown.inSeconds : (shown.inSeconds / 60).round();
    final unit = short ? 'sec' : 'min';
    final cues = focus == null
        ? null
        : widget.ride.sections[focus.kind]!.fold<int>(
            0,
            (n, entry) => n + entry.cues.length,
          );
    final caption = cues == null
        ? (omitted ? '$unit shown' : unit)
        : (cues == 1 ? 'cue' : 'cues');

    return Padding(
      padding: const EdgeInsets.only(top: 18),
      child: LayoutBuilder(
        builder: (context, box) {
          final size = math.min(122.0, box.maxWidth * .39);
          final gap = box.maxWidth >= 300 ? 22.0 : 12.0;
          final scale = MediaQuery.textScalerOf(context).scale(13) / 13;
          final stacked = box.maxWidth - size - gap < 16 + 98 * scale;
          return Row(
            children: [
              SizedBox.square(
                dimension: size,
                child: AnimatedSwitcher(
                  duration: AppMotion.duration(context, AppMotion.control),
                  child: CustomPaint(
                    key: ValueKey(focus?.kind),
                    painter: _Ring(slices, shown, focus?.kind),
                    child: Center(
                      child: SizedBox.square(
                        dimension: size * .64,
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('${cues ?? value}', style: heading),
                              Text(
                                caption,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: gap),
              Expanded(
                child: Column(
                  children: [
                    for (final slice in slices) _legend(slice, stacked),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _legend(_Slice slice, bool stacked) {
    final active = selected == slice.kind;
    final labels = [
      Text(
        slice.kind.label,
        style: TextStyle(
          color: slice.color,
          fontSize: 13,
          fontWeight: FontWeight.w600,
          decoration: active ? TextDecoration.underline : null,
          decorationColor: slice.color,
        ),
      ),
      Text(
        durationToMMSS(slice.time),
        style: digits.copyWith(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    ];
    return Semantics(
      selected: active,
      button: true,
      hint: active ? 'Show ride time' : 'Show cue count',
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => selected = active ? null : slice.kind),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.symmetric(vertical: 5),
          child: Row(
            children: [
              Icon(Icons.circle, color: slice.color, size: 8),
              const SizedBox(width: 7),
              Expanded(
                child: stacked
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: labels,
                      )
                    : Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        spacing: 6,
                        children: labels,
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Ring extends CustomPainter {
  const _Ring(this.slices, this.shown, this.selected);
  final List<_Slice> slices;
  final Duration shown;
  final PlaylistKind? selected;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = size.shortestSide * .11;
    final bounds = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    var start = -math.pi / 2;
    for (final slice in slices) {
      final sweep =
          2 * math.pi * slice.time.inMicroseconds / shown.inMicroseconds;
      // Leave a small seam without erasing a very short section.
      final gap = slices.length == 1 ? 0.0 : math.min(.07, sweep / 3);
      paint.color = selected == null || selected == slice.kind
          ? slice.color
          : slice.color.withValues(alpha: .22);
      canvas.drawArc(bounds, start + gap / 2, sweep - gap, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_Ring old) =>
      selected != old.selected || !listEquals(slices, old.slices);
}
