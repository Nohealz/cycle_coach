import 'package:flutter/gestures.dart' show kDoubleTapTimeout;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/class_player/domain/live_session.dart';
import '../settings/preferences.dart';
import '../theme/app_theme.dart';
import 'connectors/connector_registry.dart';
import 'music_terms.dart';

enum MusicChoice { connected, silent, cancelled }

/// Only called from a deliberate Connect action, never a background check.
Future<MusicChoice> requestMusicConnection(
  BuildContext context,
  WidgetRef ref,
) async {
  final store = ref.read(preferencesProvider.notifier);
  await store.ready;
  if (!context.mounted) return MusicChoice.cancelled;
  if (ref.read(sessionProvider) != null) {
    notice(context, 'End the current session before connecting music.');
    return MusicChoice.cancelled;
  }
  if (store.current.musicAcceptedAt == null) {
    final proceed = await showModalBottomSheet<bool>(
      context: context,
      sheetAnimationStyle: AppMotion.sheet(context),
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: ink,
      constraints: const BoxConstraints(maxWidth: 530),
      builder: (_) => const _Agreement(),
    );
    if (!context.mounted || ref.read(sessionProvider) != null) {
      return MusicChoice.cancelled;
    }
    if (proceed != true) {
      return proceed == false ? MusicChoice.silent : MusicChoice.cancelled;
    }
  }
  if (store.current.musicAcceptedAt == null) return MusicChoice.cancelled;
  await connectAfterAcceptance(ref);
  return MusicChoice.connected;
}

class _Agreement extends ConsumerStatefulWidget {
  const _Agreement();

  @override
  ConsumerState<_Agreement> createState() => _AgreementState();
}

class _AgreementState extends ConsumerState<_Agreement> {
  bool saving = false;
  bool accepted = false;
  String? error;
  final scroll = ScrollController();

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  Future<void> agree() async {
    if (saving) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await ref.read(preferencesProvider.notifier).acceptMusicTerms();
      if (!mounted) return;
      if (scroll.hasClients) scroll.jumpTo(0);
      setState(() => accepted = true);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not save your choice. Please try again.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = ref.read(musicProvider).source == 'preview';
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        controller: scroll,
        padding: const EdgeInsets.fromLTRB(22, 0, 22, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(Icons.headphones_rounded, color: aqua, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    preview ? 'SILENT PREVIEW' : 'MUSIC & CONNECTIONS',
                    style: accentLabel.copyWith(color: aqua),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                accepted ? 'Music terms accepted' : 'Rehearse with Apple Music',
                style: heading.copyWith(fontSize: 25),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              accepted
                  ? preview
                        ? 'Open the fictional library to try synchronized cues. This preview stays silent and never connects to Apple.'
                        : 'Your choice is saved on this device. Connect to use your library. Your iPhone may ask for permission separately.'
                  : 'Choose songs from your library and see your coaching cues as each song plays. Tap a cue in the editor to jump to that moment.',
              style: const TextStyle(color: muted, height: 1.42, fontSize: 15),
            ),
            const SizedBox(height: 18),
            if (!accepted) ...[
              DecoratedBox(
                decoration: BoxDecoration(
                  color: panel,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Column(
                    children: [
                      for (final (i, message) in musicSummary.indexed) ...[
                        if (i != 0) const Divider(height: 1, color: line),
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                const [
                                  Icons.person_outline,
                                  Icons.music_note_outlined,
                                  Icons.groups_outlined,
                                  Icons.shopping_bag_outlined,
                                ][i],
                                color: lime,
                                size: 20,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  message,
                                  style: const TextStyle(
                                    fontSize: 14,
                                    height: 1.38,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Wrap(
                alignment: WrapAlignment.center,
                children: [
                  TextButton(
                    onPressed: () => showMusicTerms(context),
                    child: const Text('Music Terms'),
                  ),
                  TextButton(
                    onPressed: () => showPrivacy(context),
                    child: const Text('Privacy Policy'),
                  ),
                  const _AppleTermsLink(),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                preview
                    ? 'Preview only. Your choice stays in this browser. No Apple account is used.'
                    : 'By tapping I agree, I accept the Cycle Coach Music Terms. My iPhone controls library permission separately.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
            ],
            if (error != null)
              Semantics(
                liveRegion: true,
                child: Text(
                  error!,
                  style: const TextStyle(color: Colors.amber),
                ),
              ),
            if (accepted)
              // These buttons share a position. A second tap on "I agree"
              // must never authorize library access.
              TweenAnimationBuilder<double>(
                duration: kDoubleTapTimeout,
                tween: Tween(begin: 0.0, end: 1.0),
                builder: (context, progress, child) => FilledButton(
                  onPressed: progress < 1 || saving
                      ? null
                      : () {
                          if (ModalRoute.isCurrentOf(context) == true) {
                            Navigator.pop(context, true);
                          }
                        },
                  child: child,
                ),
                child: Text(
                  preview ? 'Connect test library' : 'Connect Apple Music',
                ),
              )
            else
              FilledButton(
                onPressed: saving ? null : agree,
                child: const Text('I agree'),
              ),
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(context, false),
              child: const Text(
                'Continue without music',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Future<void> showMusicTerms(BuildContext context) => _read(
  context,
  'Music Terms',
  musicTerms,
  'Cycle Coach · Version $musicTermsRevision',
);
Future<void> showPrivacy(BuildContext context) =>
    _read(context, 'Privacy Policy', privacySections, 'Cycle Coach · iPhone');

Future<void> _read(
  BuildContext context,
  String title,
  List<NoticeSection> sections,
  String label,
) => Navigator.push<void>(
  context,
  MaterialPageRoute(
    builder: (context) => Scaffold(
      appBar: AppBar(title: Text(title)),
      body: PageBody(
        width: 600,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 30),
          children: [
            Text(
              label,
              style: const TextStyle(color: aqua, fontWeight: FontWeight.bold),
            ),
            for (final (index, section) in sections.indexed) ...[
              const SizedBox(height: 22),
              Semantics(
                header: true,
                child: Text(
                  '${index + 1}. ${section.$1}',
                  style: heading.copyWith(fontSize: 18),
                ),
              ),
              const SizedBox(height: 7),
              Text(
                section.$2,
                style: const TextStyle(
                  fontSize: 15,
                  height: 1.5,
                  color: Color(0xffd6dede),
                ),
              ),
            ],
            const SizedBox(height: 12),
            if (sections == musicTerms) ...[
              const _AppleTermsLink(),
              TextButton(
                onPressed: () => showPrivacy(context),
                child: const Text('Privacy Policy'),
              ),
            ] else if (privacyPolicyUrl.startsWith('https://'))
              TextButton(
                onPressed: () => _open(context, privacyPolicyUrl),
                child: const Text('View online policy'),
              ),
            OutlinedButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Done'),
            ),
          ],
        ),
      ),
    ),
  ),
);

class _AppleTermsLink extends StatelessWidget {
  const _AppleTermsLink();
  @override
  Widget build(BuildContext context) => TextButton.icon(
    onPressed: () => _open(context, appleTermsUrl),
    icon: const Icon(Icons.open_in_new, size: 16),
    label: const Text('Apple terms'),
  );
}

Future<void> _open(BuildContext context, String url) async {
  try {
    if (await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication)) {
      return;
    }
  } catch (_) {
    // The offline agreement stays available if no browser can handle the URL.
  }
  if (context.mounted) {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Open this link in your browser'),
        content: SelectableText(url),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Done'),
          ),
        ],
      ),
    );
  }
}
