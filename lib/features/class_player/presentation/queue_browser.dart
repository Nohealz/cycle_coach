import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/models/cue_card.dart';
import 'package:cycle_coach/shared/services/audio_player_service.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

typedef EditCue = void Function(int index, CueCard? cue);

class TrackCues extends StatelessWidget {
  const TrackCues(
    this.p,
    this.index, {
    super.key,
    required this.edit,
    required this.remove,
  });
  final RidePlayer p;
  final int index;
  final EditCue? edit;
  final EditCue? remove;
  @override
  Widget build(BuildContext context) {
    final live = index == p.index;
    final cues = p.queue[index].entry.cues;
    final accent = sectionColor(p.queue[index].kind, p.preferences);
    return Column(
      children: [
        Row(
          children: [
            const Expanded(child: Text('TRACK CUES', style: accentLabel)),
            TextButton.icon(
              onPressed: edit == null ? null : () => edit!(index, null),
              icon: const Icon(Icons.add),
              label: Text(live ? 'Mark cue' : 'Add cue'),
            ),
          ],
        ),
        for (final c in cues)
          ListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            leading: Text(
              durationToMMSS(c.offset),
              style: digits.copyWith(color: accent),
            ),
            title: Text(
              c.title,
              style: TextStyle(
                fontWeight: live && c == p.cues.current
                    ? FontWeight.w800
                    : null,
              ),
            ),
            trailing: PopupMenuButton<String>(
              tooltip: 'Cue options',
              enabled: edit != null,
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit cue')),
                PopupMenuItem(value: 'remove', child: Text('Delete cue')),
              ],
              onSelected: (s) =>
                  s == 'edit' ? edit?.call(index, c) : remove?.call(index, c),
            ),
            onTap: edit == null ? null : () => edit!(index, c),
          ),
      ],
    );
  }
}

class QueueBrowser extends StatelessWidget {
  const QueueBrowser(
    this.p,
    this.view, {
    super.key,
    required this.browse,
    required this.edit,
    required this.remove,
    required this.play,
  });
  final RidePlayer p;
  final int view;
  final ValueChanged<int> browse;
  final ValueChanged<int> play;
  final EditCue? edit, remove;
  @override
  Widget build(BuildContext context) {
    final kind = p.queue[view].kind;
    final color = sectionColor(kind, p.preferences);
    final first = p.first(kind);
    final count = p.queue.skip(first).takeWhile((q) => q.kind == kind).length;
    return ListView.builder(
      key: PageStorageKey(kind),
      padding: const EdgeInsets.only(top: 8, bottom: 18),
      itemCount: count + 1,
      itemBuilder: (_, i) {
        if (i == 0) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              'PREVIEW   /   ${kind.title.toUpperCase()}   ·   ${trackCount(count)}',
              style: accentLabel.copyWith(color: color),
            ),
          );
        }
        final index = first + i - 1;
        final entry = p.queue[index].entry;
        final selected = view == index;
        final live = index == p.index;
        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: panel,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? color : Colors.transparent),
          ),
          child: Column(
            children: [
              ListTile(
                onTap: () => browse(index),
                leading: live
                    ? Icon(
                        Icons.graphic_eq,
                        color: color,
                        semanticLabel: 'Live track',
                      )
                    : Text('$i', style: digits.copyWith(color: muted)),
                title: Text(
                  entry.song.title,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${live ? "LIVE  ·  " : ""}${entry.song.artist}\n${durationToMMSS(entry.song.duration)}  ·  ${cueCount(entry.cues.length)}',
                ),
                trailing: Icon(
                  selected ? Icons.expand_less : Icons.expand_more,
                  color: color,
                ),
              ),
              if (selected)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Column(
                    children: [
                      TrackCues(p, index, edit: edit, remove: remove),
                      if (!live && !(kind == p.nextSection && index == first))
                        OutlinedButton.icon(
                          onPressed: p.locked || p.busy
                              ? null
                              : () => play(index),
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Play this track'),
                        ),
                      const SizedBox(height: 10),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
