import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'features/updates/launch_update.dart';

void bootstrap() {
  WidgetsFlutterBinding.ensureInitialized();
  final ios =
      !kIsWeb && kReleaseMode && defaultTargetPlatform == TargetPlatform.iOS;
  final startup = ios ? LaunchUpdate.check(client: http.Client()) : null;
  runApp(
    ProviderScope(
      overrides: [
        if (startup != null) launchUpdateProvider.overrideWith((_) => startup),
      ],
      child: const App(),
    ),
  );
}
