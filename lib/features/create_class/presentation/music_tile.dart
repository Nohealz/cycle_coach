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

class MusicTile extends StatefulWidget {
  const MusicTile({
    super.key,
    required this.entry,
    required this.device,
    required this.selected,
    required this.single,
    required this.onTap,
  });
  final Entry entry;
  final DeviceLibrary? device;
  final bool selected, single;
  final VoidCallback onTap;
  @override
  State<MusicTile> createState() => _MusicTileState();
}

class _MusicTileState extends State<MusicTile> {
  @override
  Widget build(BuildContext context) {
    final s = widget.entry.song;
    return Semantics(
      button: true,
      selected: widget.selected,
      child: InkWell(
        onTap: widget.onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              TrackArtwork(
                key: ValueKey((s.id, widget.device)),
                entry: widget.entry,
                device: widget.device,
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
                        color: widget.selected ? lime : Colors.white,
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
                widget.selected,
                child: Icon(
                  widget.single
                      ? Icons.chevron_right
                      : widget.selected
                      ? Icons.check_circle
                      : Icons.add_circle_outline,
                  color: widget.selected ? lime : aqua,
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
      : widget.device?.artwork(widget.entry.song.appleMusicId!);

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
