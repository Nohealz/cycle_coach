import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

/// The chooser never starts playback. Only an explicit confirmation returns
/// a device-local library ID to the editor or the player.
class SongReview extends StatefulWidget {
  const SongReview(
    this.entry,
    this.issue, {
    required this.onUse,
    this.onSkip,
    this.onRetry,
    super.key,
  });
  final Entry entry;
  final LibraryIssue issue;
  final ValueChanged<String>? onUse;
  final VoidCallback? onSkip, onRetry;

  @override
  State<SongReview> createState() => _SongReviewState();
}

class _SongReviewState extends State<SongReview> {
  String? selected;
  bool copied = false;

  Future<void> copyDetails() async {
    final issue = widget.issue;
    // Deliberately omit track names, class names, account and library IDs.
    final provider = widget.entry.song.source == 'preview'
        ? 'Test library'
        : 'Apple Music';
    final report = [
      'Cycle Coach · $provider · ${issue.code}',
      if (issue.summary != null) issue.summary!,
      'Saved duration ${widget.entry.song.duration.inSeconds}s',
      for (final (i, copy) in issue.copies.indexed)
        'Copy ${i + 1} · ${copy.rating} · ${copy.duration.inMilliseconds}ms · '
            '${copy.playable ? "playback parameters present" : "unavailable"}',
    ].join('\n');
    try {
      await Clipboard.setData(ClipboardData(text: report));
      if (mounted) setState(() => copied = true);
    } catch (_) {
      if (mounted) notice(context, 'Unable to copy details.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final song = widget.entry.song;
    final issue = widget.issue;
    final choose = widget.onUse != null && issue.canChoose;
    final adding = widget.onRetry != null;
    final String description;
    if (choose) {
      description = issue.code != 'ambiguous'
          ? 'That copy could not be verified. Choose a different version.'
          : adding
          ? 'Choose the version to add to your class.'
          : 'Choose the version to use in this class. Your theme and cues stay in place.';
    } else if (adding && issue.isTrackIssue) {
      description =
          'No playable match for this selection. Retry or choose a different version in your library.';
    } else if (adding && issue.code == 'lookup_failed') {
      description = 'Could not read the music library. Open Music, then retry.';
    } else {
      description = issue.canChoose
          ? 'End the class and reopen the player to change the recording.'
          : issue.message;
    }
    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 26),
      scrollable: true,
      title: Text(
        choose
            ? 'Choose a copy'
            : adding
            ? 'Song not added'
            : 'Song details',
      ),
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            song.title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          Text(
            '${song.artist} · ${durationToMMSS(song.duration)}',
            style: const TextStyle(color: muted),
          ),
          const SizedBox(height: 12),
          Text(description),
          for (final (i, copy) in issue.copies.indexed)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: _copyTile(context, i, copy, choose),
            ),
          const Divider(height: 26),
          if (issue.summary case final summary?)
            Text(summary, style: const TextStyle(color: muted, fontSize: 13)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: copyDetails,
              icon: Icon(
                copied ? Icons.check_rounded : Icons.copy_rounded,
                size: 17,
              ),
              label: Text(copied ? 'Details copied' : 'Copy details'),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(choose || adding ? 'Cancel' : 'Done'),
        ),
        if (widget.onSkip != null)
          TextButton(onPressed: widget.onSkip, child: const Text('Skip song')),
        if (adding && !choose)
          FilledButton(onPressed: widget.onRetry, child: const Text('Retry')),
        if (choose)
          FilledButton(
            onPressed: selected == null ? null : () => widget.onUse!(selected!),
            child: const Text('Use this copy'),
          ),
      ],
    );
  }

  Widget _copyTile(
    BuildContext context,
    int index,
    LibraryCopy copy,
    bool choose,
  ) {
    final active = selected == copy.id;
    final color = active ? lime : muted;
    final added = copy.added;
    final info = [
      copy.album,
      durationToMMSS(
        Duration(seconds: (copy.duration.inMilliseconds / 1000).round()),
      ),
      if (added != null)
        'Added ${MaterialLocalizations.of(context).formatMediumDate(added)} ${added.year}',
      if (!copy.playable) 'Playback unavailable',
    ].join(' · ');
    return Semantics(
      selected: active,
      child: Material(
        color: active ? lime.withValues(alpha: .08) : ink,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: active ? lime : line),
          borderRadius: BorderRadius.circular(12),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: choose && copy.playable
              ? () => setState(() => selected = copy.id)
              : null,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Copy ${index + 1} · ${copy.rating}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: copy.playable ? Colors.white : muted,
                        ),
                      ),
                      Text(
                        info,
                        style: const TextStyle(fontSize: 13, color: muted),
                      ),
                    ],
                  ),
                ),
                if (choose && copy.playable)
                  Icon(
                    active ? Icons.check_circle : Icons.radio_button_unchecked,
                    color: color,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
