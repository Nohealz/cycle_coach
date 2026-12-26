import 'dart:async';

import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/music/song_review.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:flutter/material.dart';

/// Check the exact recording before mutating a draft. The picker stays
/// underneath with its selection intact if the instructor cancels.
Future<List<Entry>?> checkSelection(
  BuildContext context,
  MusicConnector music,
  List<Entry> songs,
) async {
  if (!music.supportsLibraryCopies ||
      !songs.any((e) => e.song.source == music.source)) {
    return songs;
  }
  FocusScope.of(context).unfocus();
  return showDialog<List<Entry>>(
    context: context,
    barrierDismissible: false,
    barrierColor: Colors.transparent,
    animationStyle: AnimationStyle.noAnimation,
    builder: (_) => _SelectionCheck(music, songs),
  );
}

class _SelectionCheck extends StatefulWidget {
  const _SelectionCheck(this.music, this.songs);
  final MusicConnector music;
  final List<Entry> songs;

  @override
  State<_SelectionCheck> createState() => _SelectionCheckState();
}

class _SelectionCheckState extends State<_SelectionCheck> {
  final accepted = <Entry>[];
  int index = 0;
  LibraryIssue? issue;
  Timer? delay;
  bool visible = false;

  @override
  void initState() {
    super.initState();
    // A fast successful check should not flash a progress dialog.
    delay = Timer(const Duration(milliseconds: 350), () {
      setState(() => visible = true);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) verify();
    });
  }

  @override
  void dispose() {
    delay?.cancel();
    super.dispose();
  }

  Future<void> verify({String? copyId, bool skip = false}) async {
    final previous = issue;
    if (previous != null) {
      setState(() {
        issue = null;
        if (skip) index++;
      });
    }
    while (index < widget.songs.length) {
      final song = widget.songs[index];
      final candidate = copyId == null
          ? song
          : song.withLibrarySongId(
              copyId,
              rating: previous?.copies
                  .where((c) => c.id == copyId)
                  .firstOrNull
                  ?.rating,
            );
      LibraryIssue? failure;
      if (candidate.song.source == widget.music.source) {
        try {
          if (!await widget.music.available(candidate)) {
            failure = const LibraryIssue('unplayable');
          }
        } on LibraryIssue catch (error) {
          failure = error;
        } catch (_) {
          failure = const LibraryIssue('lookup_failed');
        }
        if (!mounted || ModalRoute.of(context)?.isActive != true) return;
      }
      if (failure != null) {
        delay?.cancel();
        final problem = copyId != null && previous != null
            ? failure.afterSelection(previous, copyId, song.song.id)
            : failure;
        setState(() {
          visible = true;
          issue = problem;
        });
        return;
      }
      accepted.add(candidate);
      copyId = null;
      index++;
      if (visible) setState(() {});
    }
    if (!mounted) return;
    if (ModalRoute.isCurrentOf(context) == true) {
      Navigator.pop(context, accepted);
    } else {
      // FileInbox can temporarily push import review over this dialog.
      // Retain completed work, without popping the route above us.
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    if (index >= widget.songs.length) {
      if (ModalRoute.isCurrentOf(context) == true) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && ModalRoute.isCurrentOf(context) == true) {
            Navigator.pop(context, accepted);
          }
        });
      }
      return const SizedBox.shrink();
    }
    if (!visible) {
      return const SizedBox.shrink();
    }
    final problem = issue;
    final song = widget.songs[index];
    final count = widget.songs.length;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: AppMotion.duration(context, AppMotion.control),
      builder: (_, opacity, child) => Opacity(opacity: opacity, child: child),
      child: ColoredBox(
        color: Colors.black54,
        child: problem != null
            ? SongReview(
                song,
                problem,
                key: ObjectKey(problem),
                onUse: (id) => verify(copyId: id),
                onRetry: () => verify(),
                onSkip: count > 1 ? () => verify(skip: true) : null,
              )
            : AlertDialog(
                scrollable: true,
                title: Text(
                  count == 1
                      ? 'Checking song'
                      : 'Checking song ${index + 1} of $count',
                ),
                content: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(song.song.title),
                    const SizedBox(height: 16),
                    LinearProgressIndicator(
                      value: count == 1 ? null : index / count,
                    ),
                  ],
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Cancel'),
                  ),
                ],
              ),
      ),
    );
  }
}
