import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cycle_coach/shared/services/class_focus.dart';
import 'package:cycle_coach/shared/settings/preferences.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'package:cycle_coach/features/class_player/domain/live_session.dart';

class ClassFocusSettings extends ConsumerStatefulWidget {
  const ClassFocusSettings({super.key});
  @override
  ConsumerState<ClassFocusSettings> createState() => _ClassFocusSettingsState();
}

class _ClassFocusSettingsState extends ConsumerState<ClassFocusSettings> {
  bool working = false;
  static const exceptions =
      'Alarms, critical alerts, emergency contacts with Emergency Bypass, allowed calls and notifications can still sound or vibrate. Answering a call, starting other audio or losing a speaker connection can pause music.';

  Future<void> enable(bool value) async {
    if (value &&
        !await confirm(
          context,
          'Run your Focus shortcut?',
          'On the first Play of a class with music, Cycle Coach opens your shortcut and sends only the expected minutes. Check the Focus icon when you return.\n\n$exceptions\n\nA timer can expire during a pause or loop. Ending early leaves Focus on until the timer expires.',
          'Enable',
        )) {
      return;
    }
    if (!mounted || ref.read(sessionProvider) != null) return;
    setState(() => working = true);
    try {
      await ref.read(preferencesProvider.notifier).set(Pref.classFocus, value);
    } catch (_) {
      if (mounted) notice(context, 'Could not save the Focus setting.');
    } finally {
      if (mounted) setState(() => working = false);
    }
  }

  Future<void> launch({required bool test}) async {
    if (working || ref.read(sessionProvider) != null) return;
    setState(() => working = true);
    final ok = test
        ? await ClassFocus.run(1)
        : await ClassFocus.openShortcuts();
    if (!mounted) return;
    setState(() => working = false);
    if (test || !ok) {
      notice(
        context,
        ok
            ? 'Shortcut finished. Check for Class Focus in Control Center.'
            : 'Shortcut unavailable or canceled. Check the name and actions, or use Control Center.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final enabled = ref.watch(preferencesProvider).get(Pref.classFocus);
    final active = ref.watch(sessionProvider) != null;
    final locked = active || working;
    return Column(
      children: [
        SwitchListTile(
          value: enabled,
          onChanged: locked ? null : enable,
          title: const Text('Run Class Focus shortcut'),
          subtitle: Text(
            active
                ? 'Change this after ending your session.'
                : enabled
                ? 'Opens Shortcuts once before music starts. Check Focus in Control Center. Alarms and emergency alerts can still interrupt.'
                : 'Optional. Set up your shortcut below to reduce interruptions.',
          ),
        ),
        ExpansionTile(
          key: const PageStorageKey('class-focus'),
          title: const Text('Set up Class Focus'),
          subtitle: const Text('Setup, test and interruption limits'),
          leading: const Icon(Icons.notifications_off_outlined),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'What can still interrupt?',
              style: TextStyle(fontWeight: FontWeight.bold, color: aqua),
            ),
            const SizedBox(height: 6),
            const Text(exceptions),
            const SizedBox(height: 14),
            const Text(
              '1. Create a Focus',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              'In iPhone Settings → Focus → + → Custom, name it Class. Under People and Apps, choose Allow Notifications From and leave both lists empty. Allow calls from allowed people only. Turn off repeated calls, Time Sensitive Notifications and Intelligent Breakthrough if shown.',
            ),
            const SizedBox(height: 14),
            const Text(
              '2. Create an iPhone shortcut',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              'In Shortcuts, tap + and give your shortcut this exact name.',
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(ClassFocus.name, style: TextStyle(color: aqua)),
              trailing: IconButton(
                tooltip: 'Copy shortcut name',
                icon: const Icon(Icons.copy),
                onPressed: () async {
                  try {
                    await Clipboard.setData(
                      const ClipboardData(text: ClassFocus.name),
                    );
                    if (context.mounted) {
                      notice(context, 'Shortcut name copied.');
                    }
                  } catch (_) {
                    if (context.mounted) {
                      notice(context, 'Could not copy the name.');
                    }
                  }
                },
              ),
            ),
            const Text(
              'Add these actions in order. Use the variable picker for each input.\n\n'
              '• Get Numbers from Input → Shortcut Input.\n'
              '• Adjust Date → Add the Numbers as minutes to Current Date.\n'
              '• Set Focus → Turn Class on until Time. Choose Adjusted Date as the time.\n\n'
              'Save the shortcut. Cycle Coach sends the minutes left in the playlist, rounded up, plus 10 minutes. No song or class details are sent.',
            ),
            OutlinedButton(
              onPressed: locked ? null : () => launch(test: false),
              child: const Text('Open Shortcuts'),
            ),
            const SizedBox(height: 12),
            const Text(
              '3. Test before enabling',
              style: TextStyle(fontWeight: FontWeight.bold),
            ),
            const Text(
              'The test requests Class Focus for one minute and may replace an active Focus. Approve any Shortcuts prompts. Check Control Center when you return. Cycle Coach cannot verify that Focus is on.',
            ),
            OutlinedButton(
              onPressed: locked ? null : () => launch(test: true),
              child: const Text('Test for one minute'),
            ),
            const Text(
              'Enable the switch above after testing. Focus can expire during pauses or repeats. If you finish early, turn it off in Control Center. You can also turn on Do Not Disturb there without a shortcut.',
            ),
          ],
        ),
      ],
    );
  }
}
