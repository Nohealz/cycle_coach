import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:cycle_coach/features/classes/domain/ride.dart';
import 'package:cycle_coach/shared/music/connectors/music_connector.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/shared/utils/formatting.dart';

class MusicBadge extends StatelessWidget {
  const MusicBadge({
    super.key,
    this.small = false,
    this.playlist = false,
    this.seed = 0,
  });
  final bool small, playlist;
  final int seed;
  static const colors = [
    [Color(0xffec5177), Color(0xffa52c45)],
    [Color(0xff658ddb), Color(0xff303b78)],
    [Color(0xff529c95), Color(0xff225757)],
    [Color(0xffb580cc), Color(0xff583269)],
    [Color(0xffdb8b4d), Color(0xff8b4329)],
  ];
  @override
  Widget build(BuildContext context) => Container(
    width: small ? 46 : 66,
    height: small ? 46 : 66,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(small ? 9 : 16),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: colors[seed % colors.length],
      ),
    ),
    child: Icon(
      playlist ? Icons.queue_music_rounded : Icons.music_note_rounded,
      size: small ? 24 : 37,
      color: Colors.white,
    ),
  );
}

class MusicTile extends StatelessWidget {
  const MusicTile({
    super.key,
    required this.entry,
    required this.device,
    required this.order,
    required this.accent,
    required this.single,
    this.historyLabel,
    required this.onTap,
  });
  final Entry entry;
  final DeviceLibrary? device;
  final int? order;
  final Color accent;
  final bool single;
  final String? historyLabel;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final s = entry.song;
    final recording = entry.recording;
    final version = [
      if (recording?.rating case final rating?) rating,
      if (recording != null && (s.album?.trim().isNotEmpty ?? false))
        s.album!.trim(),
    ].join(' · ');
    return Semantics(
      button: true,
      selected: order != null,
      value: order == null ? null : 'Selection $order',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              TrackArtwork(
                key: ValueKey((s.id, device)),
                entry: entry,
                device: device,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AnimatedDefaultTextStyle(
                      duration: AppMotion.duration(context, AppMotion.control),
                      style: DefaultTextStyle.of(context).style.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: order != null ? accent : Colors.white,
                      ),
                      child: Text(
                        s.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    Text(
                      s.artist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13, color: muted),
                    ),
                    if (historyLabel case final label?)
                      Text(
                        label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: aqua),
                      ),
                    if (version.isNotEmpty)
                      Text(
                        version,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12, color: aqua),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(
                durationToMMSS(s.duration),
                style: digits.copyWith(fontSize: 13, color: muted),
              ),
              const SizedBox(width: 10),
              MotionSwap(
                order,
                child: order == null
                    ? Icon(
                        single ? Icons.chevron_right : Icons.add_circle_outline,
                        color: accent,
                      )
                    : ExcludeSemantics(
                        child: Container(
                          width: 26,
                          height: 26,
                          padding: const EdgeInsets.all(4),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: accent,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$order',
                              style: digits.copyWith(
                                color: ink,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class TrackArtwork extends StatefulWidget {
  const TrackArtwork({super.key, required this.entry, required this.device});
  final Entry entry;
  final DeviceLibrary? device;
  @override
  State<TrackArtwork> createState() => _TrackArtworkState();
}

class _TrackArtworkState extends State<TrackArtwork> {
  // Resolve only visible thumbnails. Nothing is written into the class backup.
  late final Future<Uint8List?>? artwork =
      widget.entry.song.appleMusicId == null
      ? null
      : widget.device?.artwork(
          widget.entry.song.appleMusicId!,
          librarySongId: widget.entry.librarySongId,
        );

  @override
  Widget build(BuildContext context) {
    final s = widget.entry.song;
    final fallback = MusicBadge(
      small: true,
      seed: s.artist.codeUnits.fold<int>(0, (a, b) => a + b),
    );

    return FutureBuilder<Uint8List?>(
      future: artwork,
      builder: (_, snapshot) {
        if (!snapshot.hasData) return fallback;
        return ClipRRect(
          borderRadius: BorderRadius.circular(9),
          child: Image.memory(
            snapshot.data!,
            width: 46,
            height: 46,
            fit: BoxFit.cover,
            errorBuilder: (_, _, _) => fallback,
          ),
        );
      },
    );
  }
}
