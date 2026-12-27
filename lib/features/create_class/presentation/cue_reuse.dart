import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/prior_songs.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

String setCount(int n) => n == 1 ? '1 cue set' : '$n cue sets';

typedef _Choice = ({PriorCueSet? set});

/// Only offer cues after the recording check. Back cancels the add, while
/// explicitly choosing no cues accepts the selected recording unchanged.
Future<List<Entry>?> reviewCues(
  BuildContext context,
  List<Entry> tracks,
  PriorSongs prior,
  Color accent,
) async {
  final options = tracks.map(prior.matches).toList();
  if (!options.any((sets) => sets.isNotEmpty)) return tracks;
  if (tracks.length == 1) {
    final choice = await _choose(
      context,
      tracks.single,
      options.single,
      accent,
    );
    if (choice == null) return null;
    return [choice.set?.applyTo(tracks.single) ?? tracks.single];
  }
  return Navigator.push<List<Entry>>(
    context,
    MaterialPageRoute(builder: (_) => _ReviewBatch(tracks, options, accent)),
  );
}

Future<_Choice?> _choose(
  BuildContext context,
  Entry entry,
  List<PriorCueSet> sets,
  Color accent, {
  bool inBatch = false,
  PriorCueSet? current,
}) => Navigator.push<_Choice>(
  context,
  MaterialPageRoute(
    builder: (_) => _ChooseCues(entry, sets, accent, inBatch, current),
  ),
);

class _ChooseCues extends StatefulWidget {
  const _ChooseCues(
    this.entry,
    this.sets,
    this.accent,
    this.inBatch,
    this.current,
  );
  final Entry entry;
  final List<PriorCueSet> sets;
  final Color accent;
  final bool inBatch;
  final PriorCueSet? current;
  @override
  State<_ChooseCues> createState() => _ChooseCuesState();
}

class _ChooseCuesState extends State<_ChooseCues> {
  late PriorCueSet selected = widget.current ?? widget.sets.first;
  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    return Scaffold(
      appBar: AppBar(title: const Text('Choose cues')),
      body: PageBody(
        width: 620,
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(entry.song.title, style: heading),
            Text(
              [
                entry.song.artist,
                if (entry.rating != null) entry.rating!,
                durationToMMSS(entry.song.duration),
              ].join(' · '),
              style: const TextStyle(color: muted),
            ),
            const SizedBox(height: 24),
            Text(
              'FROM PRIOR CLASSES',
              style: accentLabel.copyWith(color: aqua),
            ),
            const SizedBox(height: 12),
            for (final set in widget.sets)
              _SetCard(
                set,
                widget.accent,
                selected == set,
                () => setState(() => selected = set),
              ),
          ],
        ),
      ),
      bottomNavigationBar: _Actions(
        accent: widget.accent,
        label:
            'Use ${cueCount(selected.cues.length)}${selected.theme.isEmpty ? '' : ' and theme'}',
        onAccept: () => Navigator.pop(context, (set: selected)),
        skip: widget.inBatch ? 'No cues for this song' : 'Add without cues',
        onSkip: () => Navigator.pop<_Choice>(context, (set: null)),
      ),
    );
  }
}

class _SetCard extends StatelessWidget {
  const _SetCard(this.set, this.accent, this.active, this.select);
  final PriorCueSet set;
  final Color accent;
  final bool active;
  final VoidCallback select;
  @override
  Widget build(BuildContext context) {
    final source = set.theme.isEmpty ? 'No theme' : set.source;
    final more = set.classCount > 1 ? ' +${set.classCount - 1} more' : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: active
            ? Color.alphaBlend(accent.withValues(alpha: .055), panel)
            : panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: active ? accent : panel),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            ListTile(
              onTap: select,
              selected: active,
              selectedColor: accent,
              title: Text(
                set.label,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                '$source$more · ${cueCount(set.cues.length)}',
                style: const TextStyle(color: muted),
              ),
              trailing: Icon(
                active ? Icons.check_circle : Icons.radio_button_unchecked,
              ),
            ),
            MotionReveal(
              open: active,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: Column(
                  children: [
                    const Divider(),
                    for (final cue in set.cues)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 5),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              durationToMMSS(cue.offset),
                              style: digits.copyWith(color: aqua),
                            ),
                            const SizedBox(width: 14),
                            Expanded(child: Text(cue.title)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ReviewBatch extends StatefulWidget {
  const _ReviewBatch(this.tracks, this.options, this.accent);
  final List<Entry> tracks;
  final List<List<PriorCueSet>> options;
  final Color accent;
  @override
  State<_ReviewBatch> createState() => _ReviewBatchState();
}

class _ReviewBatchState extends State<_ReviewBatch> {
  final picked = <int, PriorCueSet>{};
  Future<void> choose(int i) async {
    final result = await _choose(
      context,
      widget.tracks[i],
      widget.options[i],
      widget.accent,
      current: picked[i],
      inBatch: true,
    );
    if (result == null || !mounted) return;
    setState(() {
      if (result.set case final set?) {
        picked[i] = set;
      } else {
        picked.remove(i);
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Review cues')),
    body: PageBody(
      width: 620,
      child: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: widget.tracks.length,
        itemBuilder: (_, i) {
          final track = widget.tracks[i];
          final options = widget.options[i];
          final set = picked[i];
          return ListTile(
            contentPadding: EdgeInsets.zero,
            title: Text(track.song.title),
            subtitle: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    track.song.artist,
                    if (track.rating != null) track.rating!,
                  ].join(' · '),
                  style: const TextStyle(color: muted),
                ),
                Text(
                  set != null
                      ? '${set.label} · ${cueCount(set.cues.length)}'
                      : options.isEmpty
                      ? 'No prior cues'
                      : '${setCount(options.length)} available',
                  style: TextStyle(color: options.isEmpty ? muted : aqua),
                ),
              ],
            ),
            onTap: options.isEmpty ? null : () => choose(i),
            trailing: options.isEmpty
                ? null
                : Text(
                    set == null ? 'Choose' : 'Change',
                    style: TextStyle(color: widget.accent),
                  ),
          );
        },
      ),
    ),
    bottomNavigationBar: _Actions(
      accent: widget.accent,
      label:
          'Add ${songCount(widget.tracks.length)}${picked.isEmpty ? ' without cues' : ''}',
      onAccept: () => Navigator.pop(context, [
        for (final (i, e) in widget.tracks.indexed) picked[i]?.applyTo(e) ?? e,
      ]),
      skip: picked.isEmpty ? null : 'Add all without cues',
      onSkip: () => Navigator.pop(context, widget.tracks),
    ),
  );
}

class _Actions extends StatelessWidget {
  const _Actions({
    required this.accent,
    required this.label,
    required this.onAccept,
    required this.skip,
    required this.onSkip,
  });
  final Color accent;
  final String label;
  final String? skip;
  final VoidCallback onAccept, onSkip;
  @override
  Widget build(BuildContext context) => SafeArea(
    minimum: const EdgeInsets.fromLTRB(16, 8, 16, 10),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: ink,
          ),
          onPressed: onAccept,
          child: Text(label, textAlign: TextAlign.center),
        ),
        if (skip case final text?) ...[
          const SizedBox(height: 6),
          OutlinedButton(
            style: OutlinedButton.styleFrom(foregroundColor: accent),
            onPressed: onSkip,
            child: Text(text, textAlign: TextAlign.center),
          ),
        ],
      ],
    ),
  );
}
