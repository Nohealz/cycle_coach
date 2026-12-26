import 'package:flutter/material.dart';
import 'package:cycle_coach/features/create_class/presentation/song_theme.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

/// Seek on release only. Do not enqueue platform calls on every pointer event.
class Transport extends StatefulWidget {
  const Transport(this.player, {super.key, this.mark, this.review});
  final ValueChanged<String>? review;
  final RidePlayer player;
  final VoidCallback? mark;
  @override
  State<Transport> createState() => _TransportState();
}

class _TransportState extends State<Transport> {
  double? dragging;
  int? initialMillis;
  @override
  Widget build(BuildContext context) {
    final p = widget.player;
    final reviewId = p.reviewId;
    // Keep the manual shortcut from Pre to Workout. At the end of a
    // repeating cooldown, Next returns to its first song.
    final skipTo = p.following ?? p.nextIndex;
    final max = p.length.inMilliseconds.toDouble();
    final disabled = p.busy || p.locked || max <= 0;
    final narrow =
        (MediaQuery.sizeOf(context).width < 355 ||
            p.waiting ||
            MediaQuery.textScalerOf(context).scale(16) > 17) &&
        p.queue.length > 1;
    final label = p.locked
        ? 'Locked'
        : p.playing
        ? 'Pause'
        : p.waiting
        ? 'Continue'
        : p.finished
        ? 'Replay'
        : 'Play';
    final ms = (dragging ?? p.position.inMilliseconds.toDouble()).clamp(
      0.0,
      max > 0 ? max : 1.0,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (p.error != null)
          Row(
            children: [
              Expanded(
                child: Text(
                  p.error!,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.error,
                    fontSize: 13,
                  ),
                ),
              ),
              if (reviewId != null && widget.review != null)
                TextButton(
                  onPressed: disabled || p.checkingTracks
                      ? null
                      : () => widget.review!(reviewId),
                  child: const Text('Review'),
                ),
            ],
          ),
        Row(
          children: [
            Text(
              durationToMMSS(Duration(milliseconds: ms.round())),
              style: digits,
            ),
            Expanded(
              child: Slider(
                value: ms,
                allowedInteraction: p.isSession && p.playing
                    ? SliderInteraction.slideOnly
                    : SliderInteraction.tapAndSlide,
                max: max > 0 ? max : 1.0,
                onChangeStart: (v) => initialMillis = v.round(),
                onChanged: disabled
                    ? null
                    : (v) => setState(() => dragging = v),
                onChangeEnd: (v) {
                  // Flutter also ends a slide-only gesture on a stationary tap.
                  final moved = initialMillis != v.round();
                  initialMillis = null;
                  if (dragging != null) setState(() => dragging = null);
                  if (!disabled && moved) {
                    p.seek(Duration(milliseconds: v.round()));
                  }
                },
              ),
            ),
            Text(
              durationToMMSS(p.length),
              style: digits.copyWith(color: muted),
            ),
          ],
        ),
        Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 3,
          runSpacing: 6,
          children: [
            if (p.queue.length > 1)
              IconButton(
                tooltip: 'Previous track',
                onPressed: disabled || p.index == 0
                    ? null
                    : () => p.select(p.index - 1, continuePlaying: p.playing),
                icon: const Icon(Icons.skip_previous_rounded),
              ),
            IconButton(
              tooltip: 'Back 10 seconds',
              onPressed: disabled
                  ? null
                  : () => p.seek(p.position - const Duration(seconds: 10)),
              icon: const Icon(Icons.replay_10_rounded),
            ),
            MotionSize(
              duration: AppMotion.control,
              child: FilledButton.icon(
                onPressed: disabled ? null : p.toggle,
                style: FilledButton.styleFrom(
                  padding: EdgeInsets.symmetric(horizontal: narrow ? 10 : 16),
                ),
                icon: narrow
                    ? null
                    : MotionSwap(
                        (p.busy, p.playing),
                        child: p.busy
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(p.playing ? Icons.pause : Icons.play_arrow),
                      ),
                label: MotionSwap(label, child: Text(label)),
              ),
            ),
            IconButton(
              tooltip: 'Forward 10 seconds',
              onPressed: disabled
                  ? null
                  : () => p.seek(p.position + const Duration(seconds: 10)),
              icon: const Icon(Icons.forward_10_rounded),
            ),
            if (p.queue.length > 1)
              IconButton(
                tooltip: 'Next track',
                onPressed: disabled || skipTo == null || skipTo == p.index
                    ? null
                    : () => p.select(skipTo, continuePlaying: p.playing),
                icon: const Icon(Icons.skip_next_rounded),
              ),
          ],
        ),
        if (widget.mark != null)
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: disabled
                    ? null
                    : () => p.seek(p.position - const Duration(seconds: 5)),
                child: const Text('−5s'),
              ),
              FilledButton.tonalIcon(
                onPressed: disabled ? null : widget.mark,
                icon: const Icon(Icons.add),
                label: const Text('Mark cue'),
              ),
              TextButton(
                onPressed: disabled
                    ? null
                    : () => p.seek(p.position + const Duration(seconds: 5)),
                child: const Text('+5s'),
              ),
            ],
          ),
      ],
    );
  }
}

Future<CueCard?> cueForm(
  BuildContext context,
  Entry entry,
  Duration position, {
  CueCard? cue,
  RidePlayer? live,
}) => showDialog<CueCard>(
  animationStyle: AppMotion.dialog(context),
  context: context,
  barrierDismissible: live == null,
  builder: (_) => _CueForm(entry, position, cue, live),
);

class _CueForm extends StatefulWidget {
  const _CueForm(this.entry, this.position, this.cue, this.live);
  final RidePlayer? live;
  final Entry entry;
  final Duration position;
  final CueCard? cue;
  @override
  State<_CueForm> createState() => _FormState();
}

class _FormState extends State<_CueForm> {
  late final title = TextEditingController(text: widget.cue?.title);
  // Snapshot the tap once. Playback can continue while the draft is open.
  // A cue may start at the last whole second strictly before the song ends.
  late final lastSecond =
      (widget.entry.song.duration - const Duration(microseconds: 1)).inSeconds;
  late int second = (widget.cue?.offset ?? widget.position).inSeconds.clamp(
    0,
    lastSecond,
  );
  late final time = TextEditingController(text: timestamp(second));

  String timestamp(int value) => durationToMMSS(Duration(seconds: value));

  void typeTime(String text) {
    final offset = parseDurationFromMMSS(text);
    setState(() {
      if (offset != null && offset < widget.entry.song.duration) {
        second = offset.inSeconds;
      }
      error = null;
    });
  }

  void slideTime(double value) {
    final text = timestamp(value.round());
    setState(() {
      second = value.round();
      time.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
      error = null;
    });
  }

  String? error;
  @override
  void dispose() {
    title.dispose();
    time.dispose();
    super.dispose();
  }

  void save() {
    final offset = parseDurationFromMMSS(time.text);
    if (title.text.trim().isEmpty) {
      setState(() => error = 'Enter a cue.');
      return;
    }
    if (offset == null || offset >= widget.entry.song.duration) {
      setState(() => error = 'Use mm:ss within the track.');
      return;
    }
    if (widget.entry.cues.any(
      (c) => c.id != widget.cue?.id && c.offset == offset,
    )) {
      setState(() => error = 'A cue already starts at this time.');
      return;
    }
    Navigator.pop(
      context,
      widget.cue?.copyWith(title: title.text.trim(), offset: offset) ??
          CueCard(id: newId(), title: title.text.trim(), offset: offset),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(widget.cue == null ? 'Add cue' : 'Edit cue'),
        if (widget.live != null) _PlaybackStatus(widget.live!),
      ],
    ),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: title,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Cue'),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: time,
          decoration: const InputDecoration(labelText: 'Time (mm:ss)'),
          onChanged: typeTime,
          onSubmitted: (_) => save(),
        ),
        Semantics(
          label: 'Cue time',
          child: SliderTheme(
            data: SliderTheme.of(
              context,
            ).copyWith(tickMarkShape: SliderTickMarkShape.noTickMark),
            child: Slider(
              key: const ValueKey('cue-time-slider'),
              value: second.toDouble(),
              max: lastSecond.toDouble(),
              divisions: lastSecond > 0 ? lastSecond : null,
              label: timestamp(second),
              semanticFormatterCallback: (value) => timestamp(value.round()),
              onChanged: lastSecond > 0 ? slideTime : null,
            ),
          ),
        ),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: save, child: const Text('Save')),
    ],
  );
}

class _PlaybackStatus extends StatelessWidget {
  const _PlaybackStatus(this.p);
  final RidePlayer p;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: p,
    builder: (_, _) {
      final label = p.finished
          ? 'Finished'
          : !p.playing
          ? 'Paused'
          : p.demo
          ? 'Rehearsing'
          : 'Live';
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            Icon(
              p.playing ? Icons.graphic_eq : Icons.pause,
              color: aqua,
              size: 16,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                '$label · ${p.entry.displayTitle}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13, color: aqua),
              ),
            ),
            Text(
              durationToMMSS(p.length - p.position),
              style: digits.copyWith(fontSize: 13),
            ),
          ],
        ),
      );
    },
  );
}

Future<String?> editSongTheme(
  BuildContext context,
  Entry entry,
  RidePlayer player,
) {
  var value = entry.theme;
  return showDialog<String>(
    animationStyle: AppMotion.dialog(context),
    context: context,
    barrierDismissible: false,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [const Text('Edit song theme'), _PlaybackStatus(player)],
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(entry.song.title),
          Text(entry.song.artist, style: const TextStyle(color: muted)),
          const SizedBox(height: 18),
          SongThemeField(
            initial: entry.theme,
            autofocus: true,
            onChanged: (v) => value = v,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, value.trim()),
          child: const Text('Save'),
        ),
      ],
    ),
  );
}

class CueEditor extends StatefulWidget {
  const CueEditor({super.key, required this.player});
  final RidePlayer player;
  @override
  State<CueEditor> createState() => _CueEditorState();
}

class _CueEditorState extends State<CueEditor> with WidgetsBindingObserver {
  RidePlayer get p => widget.player;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    p.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      p.interrupt();
    }
  }

  Future<void> removeCue(CueCard cue) async {
    if (!await confirm(
          context,
          'Delete cue?',
          cue.title,
          'Delete',
          destructive: true,
        ) ||
        !mounted) {
      return;
    }
    setState(
      () => p.updateEntry(p.entry.withCues([...p.entry.cues]..remove(cue))),
    );
  }

  Future<void> edit([CueCard? existing]) async {
    final result = await cueForm(context, p.entry, p.position, cue: existing);
    if (result != null && mounted) {
      setState(
        () => p.updateEntry(
          p.entry.withCues([
            for (final c in p.entry.cues)
              if (c.id != result.id) c,
            result,
          ]),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: BackButton(onPressed: () => Navigator.pop(context, p.entry)),
      title: const Text('Track cues'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, p.entry),
          child: const Text('Done'),
        ),
      ],
    ),
    body: PageBody(
      child: ListView(
        padding: const EdgeInsets.all(18),
        children: [
          Text(p.entry.displayTitle, style: heading),
          if (!p.demo || p.entry.theme.isNotEmpty)
            Text(p.entry.displaySubtitle, style: const TextStyle(color: muted)),
          const SizedBox(height: 12),
          if (p.demo)
            const Text('Silent rehearsal', style: TextStyle(color: aqua)),
          ListenableBuilder(
            listenable: p,
            builder: (context, _) => Transport(p, mark: edit),
          ),
          const Divider(),
          if (p.entry.cues.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Text(
                'Seek to a point in the track and tap Mark cue.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final c in p.entry.cues)
            ListTile(
              contentPadding: EdgeInsets.zero,
              onTap: () => p.seek(c.offset),
              title: Text(c.title),
              subtitle: Text(durationToMMSS(c.offset), style: digits),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Edit cue',
                    onPressed: () => edit(c),
                    icon: const Icon(Icons.edit_outlined),
                  ),
                  IconButton(
                    tooltip: 'Delete cue',
                    onPressed: () => removeCue(c),
                    color: Theme.of(context).colorScheme.error,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
        ],
      ),
    ),
  );
}
