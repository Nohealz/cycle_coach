import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'features/settings/presentation/settings_screen.dart';
import 'features/home/presentation/home_screen.dart';
import 'features/create_class/presentation/create_class_screen.dart';
import 'features/classes/presentation/classes_list_screen.dart';
import 'features/class_player/presentation/class_player_screen.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(path: '/', builder: (_, _) => const HomeScreen()),
      GoRoute(path: '/settings', builder: (_, _) => const SettingsScreen()),
      GoRoute(path: '/classes', builder: (_, _) => const ClassesListScreen()),
      GoRoute(
        path: '/create-class',
        builder: (_, s) =>
            CreateClassScreen(classId: s.uri.queryParameters['id']),
      ),
      GoRoute(
        path: '/class-player',
        builder: (_, s) => ClassPlayerScreen(
          classId: s.uri.queryParameters['id'],
          silent: s.uri.queryParameters['silent'] == '1',
          checkOnOpen: s.extra == ClassPlayerScreen.checkIntent,
        ),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
