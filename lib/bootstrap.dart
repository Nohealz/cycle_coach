import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'app.dart';
import 'features/updates/launch_update.dart';

void bootstrap() {
  WidgetsFlutterBinding.ensureInitialized();
  final ios =
      !kIsWeb && kReleaseMode && defaultTargetPlatform == TargetPlatform.iOS;
  runApp(
    ProviderScope(
      overrides: [if (ios) updateChecksEnabled.overrideWithValue(true)],
      child: const App(),
    ),
  );
}
