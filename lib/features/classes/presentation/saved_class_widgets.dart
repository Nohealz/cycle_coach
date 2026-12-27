import 'package:cycle_coach/features/class_player/presentation/class_player_screen.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

class SavedClassSummary extends StatelessWidget {
  const SavedClassSummary(this.ride, {super.key});

  final Ride ride;

  @override
  Widget build(BuildContext context) {
    final cues = ride.entries.fold<int>(0, (n, entry) => n + entry.cues.length);
    final details = [
      durationToMMSS(ride.duration),
      trackCount(ride.entries.length),
      cueCount(cues),
    ];
    // Keep each count with its label when larger text wraps.
    return Text(
      details.map((item) => item.replaceAll(' ', '\u00a0')).join('  •  '),
      style: const TextStyle(color: muted),
    );
  }
}

class SavedClassActions extends StatelessWidget {
  const SavedClassActions({super.key, required this.classId});

  final String classId;

  @override
  Widget build(BuildContext context) {
    final id = Uri.encodeQueryComponent(classId);
    const style = ButtonStyle(
      minimumSize: WidgetStatePropertyAll(Size(48, 46)),
      padding: WidgetStatePropertyAll(EdgeInsets.all(8)),
    );
    return Row(
      children: [
        Expanded(
          child: FilledButton.icon(
            style: style,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Play'),
            onPressed: () => context.push(
              '/class-player?id=$id',
              extra: ClassPlayerScreen.checkIntent,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: OutlinedButton.icon(
            style: style,
            icon: const Icon(Icons.edit_outlined),
            label: const Text('Edit'),
            onPressed: () => context.push('/create-class?id=$id'),
          ),
        ),
      ],
    );
  }
}
