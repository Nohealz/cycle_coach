import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'shared/theme/app_theme.dart';
import 'app_router.dart';
import 'features/backup/file_inbox.dart';
import 'shared/settings/preferences.dart';

class App extends ConsumerWidget {
  const App({super.key, this.builder});
  final TransitionBuilder? builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final base = ref.watch(appThemeProvider);
    final prefs = ref.watch(preferencesProvider);
    final theme = !prefs.get(Pref.contrast)
        ? base
        : base.copyWith(
            scaffoldBackgroundColor: Colors.black,
            dividerColor: Colors.white54,
            colorScheme: base.colorScheme.copyWith(
              onSurface: Colors.white,
              onSurfaceVariant: Colors.white,
              outline: Colors.white70,
            ),
            textTheme: base.textTheme.apply(
              bodyColor: Colors.white,
              displayColor: Colors.white,
            ),
          );
    return MaterialApp.router(
      title: 'Cycle Coach',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: ThemeMode.dark, // default to dark for studio environment
      routerConfig: router,
      builder: (context, child) {
        final media = MediaQuery.of(context);
        final content = FutureBuilder<void>(
          future: ref.read(preferencesProvider.notifier).ready,
          builder: (_, snapshot) =>
              snapshot.connectionState == ConnectionState.done
              ? Stack(
                  fit: StackFit.expand,
                  children: [
                    FileInbox(
                      navigatorKey: router.routerDelegate.navigatorKey,
                      child: child!,
                    ),
                    if (prefs.get(Pref.dim))
                      const IgnorePointer(
                        child: ColoredBox(color: Color(0x50000000)),
                      ),
                  ],
                )
              : const ColoredBox(color: ink),
        );
        final body = builder?.call(context, content) ?? content;
        return MediaQuery(
          data: media.copyWith(
            disableAnimations:
                media.disableAnimations || prefs.get(Pref.reduce),
            highContrast: media.highContrast || prefs.get(Pref.contrast),
          ),
          child: body,
        );
      },
    );
  }
}
