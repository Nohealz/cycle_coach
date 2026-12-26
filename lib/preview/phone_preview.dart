import 'package:flutter/material.dart';
import 'package:cycle_coach/shared/theme/app_theme.dart';
import 'preview_library.dart';

// Logical layout points and representative safe areas, not physical pixels.
enum _Phone {
  se('SE', 'SE (2nd and 3rd generation)', Size(375, 667), 20),
  regular('14', '14 · 16e · 17e', Size(390, 844), 47),
  standard('16', '14 Pro · 15 · 15 Pro · 16', Size(393, 852), 59),
  max('15 Pro Max', '15 Pro Max · 16 Plus', Size(430, 932), 59),
  pro('18 Pro', '16 Pro · 17 · 17 Pro · 18 Pro', Size(402, 874), 62),
  air('Air', 'Air', Size(420, 912), 68),
  proMax('18 Pro Max', '16, 17 and 18 Pro Max', Size(440, 956), 62),
  outer('Duo outer', 'Duo · outer display', Size(466, 678), 0),
  inner('Duo inner', 'Duo · inner display', Size(951, 669), 0);

  const _Phone(this.label, this.models, this.size, this.top);
  final String label, models;
  final Size size;
  final double top;
  bool get edgeToEdge => this != se;
  bool get duo => this == outer || this == inner;

  EdgeInsets insets(bool rotated) {
    if (duo) {
      return rotated
          ? const EdgeInsets.only(top: 82, bottom: 34)
          : const EdgeInsets.only(right: 84, bottom: 34);
    }
    if (!rotated) return EdgeInsets.only(top: top, bottom: edgeToEdge ? 34 : 0);
    if (!edgeToEdge) return EdgeInsets.zero;
    if (top >= 62) {
      return EdgeInsets.fromLTRB(top, 20, top, this == air ? 29 : 20);
    }
    return EdgeInsets.fromLTRB(top, 0, top, 21);
  }
}

class PhonePreview extends StatefulWidget {
  const PhonePreview({super.key, required this.library, required this.child});
  final PreviewLibrary library;
  final Widget child;
  @override
  State<PhonePreview> createState() => _PhonePreviewState();
}

class _PhonePreviewState extends State<PhonePreview> {
  _Phone phone = _Phone.pro;
  bool choosing = false;
  bool rotated = false;
  PreviewLibrary get library => widget.library;
  Size get size => rotated ? phone.size.flipped : phone.size;
  String get dimensions => '${size.width.toInt()} × ${size.height.toInt()}';
  static const speeds = [1, 4, 12];

  void rotate() => setState(() => rotated = !rotated);
  void toggleAccess() => setState(() => library.access = !library.access);

  Widget options<T>(
    List<T> values,
    T current,
    String Function(T) label,
    ValueChanged<T> select,
  ) => SegmentedButton<T>(
    showSelectedIcon: false,
    style: SegmentedButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      selectedForegroundColor: ink,
      selectedBackgroundColor: aqua,
    ),
    segments: [
      for (final v in values) ButtonSegment(value: v, label: Text(label(v))),
    ],
    selected: {current},
    onSelectionChanged: (set) => setState(() => select(set.first)),
  );

  void chooseSize() => setState(() => choosing = !choosing);

  Widget sizeMenu() => Stack(
    children: [
      ModalBarrier(
        dismissible: true,
        onDismiss: chooseSize,
        color: Colors.black54,
        semanticsLabel: 'Close sizes',
      ),
      Center(
        child: Container(
          margin: const EdgeInsets.all(16),
          constraints: const BoxConstraints(maxWidth: 420),
          child: Material(
            color: panel,
            borderRadius: BorderRadius.circular(24),
            clipBehavior: Clip.antiAlias,
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.all(8),
              children: [
                ListTile(
                  title: const Text('iPhone size', style: heading),
                  trailing: IconButton(
                    onPressed: chooseSize,
                    icon: const Icon(Icons.close),
                  ),
                ),
                for (final model in _Phone.values)
                  ListTile(
                    selected: phone == model,
                    selectedColor: aqua,
                    title: Text(model.models),
                    trailing: Text(
                      '${model.size.width.toInt()} × ${model.size.height.toInt()}',
                      style: digits,
                    ),
                    onTap: () => setState(() {
                      phone = model;
                      choosing = false;
                    }),
                  ),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  Widget panelControls() => SingleChildScrollView(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Row(
          children: [
            CycleCoachIcon(size: 24),
            SizedBox(width: 9),
            Text(
              'WEB PREVIEW',
              style: TextStyle(
                color: aqua,
                letterSpacing: 2,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        const Text(
          'Cycle Coach',
          style: TextStyle(
            fontSize: 33,
            letterSpacing: -1,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 30),
        const Text('IPHONE SIZE', style: accentLabel),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: chooseSize,
          style: OutlinedButton.styleFrom(
            foregroundColor: aqua,
            minimumSize: const Size(0, 46),
          ),
          child: Row(
            children: [
              Expanded(child: Text('iPhone ${phone.label}')),
              const Icon(Icons.expand_more),
            ],
          ),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text('$dimensions pt', style: digits.copyWith(color: muted)),
            TextButton.icon(
              onPressed: rotate,
              icon: const Icon(Icons.screen_rotation, size: 18),
              label: const Text('Rotate'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        const Text('PLAYBACK SPEED', style: accentLabel),
        const SizedBox(height: 8),
        options(
          speeds,
          library.clock.speed,
          (s) => '$s×',
          (s) => library.clock.speed = s,
        ),
        const SizedBox(height: 25),
        const Divider(),
        const SizedBox(height: 14),
        MergeSemantics(
          child: Row(
            children: [
              const Icon(Icons.volume_off_outlined, size: 20, color: aqua),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Silent library',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                ),
              ),
              Switch(value: library.access, onChanged: (_) => toggleAccess()),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Text(
          library.access
              ? 'Open Add Song and connect to the test library. Explore 30 fictional tracks and 4 playlists without sign-in or audio.'
              : 'Library access denied for testing. Turn it back on and tap Retry. Demo tracks still work.',
          style: const TextStyle(color: muted, height: 1.5),
        ),
      ],
    ),
  );

  Widget compactControls() => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(
      children: [
        TextButton.icon(
          onPressed: chooseSize,
          icon: const Icon(Icons.phone_iphone, size: 18),
          label: Text('iPhone ${phone.label}'),
        ),
        TextButton.icon(
          onPressed: rotate,
          icon: const Icon(Icons.screen_rotation, size: 18),
          label: const Text('Rotate'),
        ),
        TextButton(
          onPressed: () => setState(() {
            library.clock.speed =
                speeds[(speeds.indexOf(library.clock.speed) + 1) %
                    speeds.length];
          }),
          child: Text('${library.clock.speed}×'),
        ),
        TextButton.icon(
          onPressed: toggleAccess,
          icon: const Icon(Icons.volume_off_outlined, size: 18),
          label: Text(library.access ? 'Silent library' : 'Access denied'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final padding = phone.insets(rotated);
    return Material(
      color: const Color(0xff101819),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(
            center: Alignment(.32, -.2),
            radius: .94,
            colors: [Color(0xff263e3e), Color(0xff101819)],
          ),
        ),
        child: Stack(
          fit: StackFit.expand,
          children: [
            ExcludeFocus(
              excluding: choosing,
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final wide =
                      constraints.maxWidth >= (size.width > 600 ? 1170 : 765);
                  return Center(
                    child: ConstrainedBox(
                      constraints: BoxConstraints(
                        maxWidth: size.width > 600 ? 1410 : 930,
                      ),
                      child: Flex(
                        direction: wide ? Axis.horizontal : Axis.vertical,
                        children: [
                          if (wide)
                            Padding(
                              padding: const EdgeInsets.only(
                                left: 32,
                                right: 24,
                              ),
                              child: SizedBox(
                                width: 292,
                                child: panelControls(),
                              ),
                            )
                          else
                            compactControls(),
                          Expanded(
                            child: Padding(
                              padding: EdgeInsets.all(wide ? 22 : 8),
                              child: Center(
                                child: FittedBox(
                                  fit: BoxFit.scaleDown,
                                  child: _Frame(
                                    phone: phone,
                                    size: size,
                                    rotated: rotated,
                                    child: MediaQuery(
                                      data: MediaQuery.of(context).copyWith(
                                        size: size,
                                        padding: padding,
                                        viewPadding: padding,
                                        viewInsets: EdgeInsets.zero,
                                      ),
                                      child: Theme(
                                        data: Theme.of(context).copyWith(
                                          platform: TargetPlatform.iOS,
                                        ),
                                        // Keep route barriers within the phone.
                                        child: Semantics(
                                          container: true,
                                          explicitChildNodes: true,
                                          child: widget.child,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (choosing) sizeMenu(),
          ],
        ),
      ),
    );
  }
}

class _Frame extends StatelessWidget {
  const _Frame({
    required this.phone,
    required this.size,
    required this.rotated,
    required this.child,
  });
  final _Phone phone;
  final Size size;
  final bool rotated;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final radius = phone.edgeToEdge ? 45.0 : 6.0;
    final island = phone.top >= 59;
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xff758485), width: 2),
        borderRadius: BorderRadius.circular(radius + 11),
        color: Colors.black,
        boxShadow: const [
          BoxShadow(
            color: Colors.black38,
            offset: Offset(0, 18),
            blurRadius: 40,
          ),
        ],
      ),
      child: SizedBox.fromSize(
        size: size,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: Stack(
            fit: StackFit.expand,
            children: [
              child,
              IgnorePointer(
                child: ExcludeSemantics(
                  child: Stack(
                    children: [
                      if (phone.duo)
                        Positioned(
                          top: 19,
                          right: 21,
                          child: const Text(
                            '9:41',
                            style: TextStyle(fontWeight: FontWeight.w600),
                          ),
                        )
                      else if (!rotated)
                        Positioned(
                          top: 0,
                          left: phone.edgeToEdge ? 34 : 12,
                          right: phone.edgeToEdge ? 26 : 12,
                          height: phone.top,
                          child: const Row(
                            children: [
                              Text(
                                '9:41',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Spacer(),
                              Icon(Icons.signal_cellular_alt, size: 17),
                              SizedBox(width: 4),
                              Icon(Icons.wifi_rounded, size: 17),
                              SizedBox(width: 4),
                              RotatedBox(
                                quarterTurns: 1,
                                child: Icon(
                                  Icons.battery_full_rounded,
                                  size: 19,
                                ),
                              ),
                            ],
                          ),
                        ),
                      if (phone.edgeToEdge) ...[
                        if (!phone.duo)
                          Align(
                            alignment: rotated
                                ? Alignment.centerLeft
                                : Alignment.topCenter,
                            child: RotatedBox(
                              quarterTurns: rotated ? 3 : 0,
                              child: Container(
                                width: island ? 124 : 154,
                                height: island ? 36 : 32,
                                margin: EdgeInsets.only(top: island ? 11 : 0),
                                decoration: BoxDecoration(
                                  color: Colors.black,
                                  borderRadius: island
                                      ? BorderRadius.circular(20)
                                      : const BorderRadius.vertical(
                                          bottom: Radius.circular(20),
                                        ),
                                ),
                              ),
                            ),
                          ),
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            width: 134,
                            height: 5,
                            margin: const EdgeInsets.only(bottom: 8),
                            decoration: BoxDecoration(
                              color: Colors.white70,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                        ),
                      ],
                    ],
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
