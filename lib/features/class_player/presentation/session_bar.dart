import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import '../domain/live_session.dart';

class SessionBar extends ConsumerWidget {
  const SessionBar({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session == null || MediaQuery.viewInsetsOf(context).bottom > 0) {
      return const SizedBox.shrink();
    }
    final p = session.player;
    return ListenableBuilder(
      listenable: p,
      builder: (context, _) {
        final accent = sectionColor(p.kind, p.preferences);
        final label = p.finished
            ? 'Complete'
            : p.playing
            ? p.demo
                  ? 'Rehearsing'
                  : 'Live'
            : p.waiting
            ? 'Waiting'
            : 'Paused';
        final cue = p.cues.current?.title;
        return Material(
          color: panel,
          child: SafeArea(
            top: false,
            child: Row(
              children: [
                Expanded(
                  child: InkWell(
                    onTap: () => context.push(session.location),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
                      child: Row(
                        children: [
                          Icon(Icons.graphic_eq_rounded, color: accent),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$label · ${p.entry.displayTitle}',
                                  style: TextStyle(
                                    color: accent,
                                    fontWeight: FontWeight.bold,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  cue ?? session.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Text(
                            durationToMMSS(p.length - p.position),
                            style: digits,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                IconButton(
                  tooltip: p.locked
                      ? 'Return to unlock'
                      : p.playing
                      ? 'Pause live class'
                      : 'Resume live class',
                  onPressed: p.locked
                      ? () => context.push(session.location)
                      : p.busy
                      ? null
                      : p.toggle,
                  icon: MotionSwap(
                    (p.locked, p.playing),
                    child: Icon(
                      p.locked
                          ? Icons.lock_outline
                          : p.playing
                          ? Icons.pause
                          : Icons.play_arrow,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
