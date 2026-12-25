import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/classes/domain/ride.dart';
import '../settings/preferences.dart';
import 'app_motion.dart';

export 'app_motion.dart';

class CycleCoachIcon extends StatelessWidget {
  const CycleCoachIcon({super.key, required this.size});
  final double size;
  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(size / 4),
    child: Image.asset(
      'web/icons/cc-bike-192.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
    ),
  );
}

Color sectionColor(PlaylistKind kind, Preferences prefs) {
  if (!prefs.get(Pref.colors)) return lime;
  return switch (kind) {
    PlaylistKind.pre => const Color(0xff87caff),
    PlaylistKind.workout => lime,
    PlaylistKind.post => const Color(0xffcbb1ff),
  };
}

const lime = Color(0xffd6fc78);
const aqua = Color(0xff88e8d6);
const ink = Color(0xff101415);
const stopRed = Color(0xffff5c5c);
const panel = Color(0xff1b2123);
const muted = Color(0xffacbabc);
const line = Color(0xff333e40);
const accentLabel = TextStyle(
  fontSize: 11,
  fontWeight: FontWeight.w700,
  letterSpacing: 1.45,
  color: muted,
);
const heading = TextStyle(
  fontSize: 23,
  fontWeight: FontWeight.w700,
  letterSpacing: -.65,
);
const digits = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
final appThemeProvider = Provider(
  (ref) => ThemeData(
    brightness: Brightness.dark,
    useMaterial3: true,
    colorScheme:
        ColorScheme.fromSeed(
          seedColor: lime,
          brightness: Brightness.dark,
        ).copyWith(
          primary: lime,
          onPrimary: ink,
          secondary: aqua,
          surface: panel,
          outline: line,
          onSurface: const Color(0xfff6faf8),
          onSurfaceVariant: muted,
        ),
    scaffoldBackgroundColor: ink,
    dividerColor: line,
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.selected) ? ink : muted,
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: panel,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(15),
        borderSide: const BorderSide(color: line),
      ),
    ),
    textButtonTheme: const TextButtonThemeData(style: AppMotion.button),
    outlinedButtonTheme: const OutlinedButtonThemeData(style: AppMotion.button),
    iconButtonTheme: const IconButtonThemeData(style: AppMotion.button),
    filledButtonTheme: FilledButtonThemeData(
      style: AppMotion.button.merge(
        FilledButton.styleFrom(
          minimumSize: const Size(48, 46),
          textStyle: const TextStyle(
            fontFamily: "Roboto",
            fontSize: 15,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: ink,
      surfaceTintColor: Colors.transparent,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: "Roboto",
        fontSize: 20,
        fontWeight: FontWeight.w700,
        color: Colors.white,
        letterSpacing: -.4,
      ),
    ),
  ),
);

class PageBody extends StatelessWidget {
  const PageBody({super.key, required this.child, this.width = 820});
  final Widget child;
  final double width;
  @override
  Widget build(BuildContext context) => SafeArea(
    child: Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: child,
      ),
    ),
  );
}

class BackLink extends StatelessWidget {
  const BackLink({super.key});
  @override
  Widget build(BuildContext context) => BackButton(
    onPressed: () => context.canPop() ? context.pop() : context.go('/'),
  );
}

void notice(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
}

Future<bool> confirm(
  BuildContext context,
  String title,
  String body,
  String action, {
  bool destructive = false,
}) async =>
    await showDialog<bool>(
      animationStyle: AppMotion.dialog(context),
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: stopRed,
                    foregroundColor: ink,
                  )
                : null,
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(action),
          ),
        ],
      ),
    ) ??
    false;

class LibraryError extends ConsumerWidget {
  const LibraryError({super.key, required this.retry});
  final VoidCallback retry;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Could not open your library. Your original data is untouched.',
            textAlign: TextAlign.center,
          ),
          TextButton(onPressed: retry, child: const Text('Retry')),
        ],
      ),
    ),
  );
}
