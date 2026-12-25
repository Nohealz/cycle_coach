import 'package:flutter/material.dart';

/// Short responses for controls, more time for content that moves other rows.
/// These durations never gate an action, a playback command, or the cue clock.
abstract final class AppMotion {
  static const control = Duration(milliseconds: 280);
  static const expand = Duration(milliseconds: 560);
  static const section = Duration(milliseconds: 620);
  static const advance = Duration(milliseconds: 740);
  static const ease = Cubic(.4, .05, .35, 1);

  static Duration duration(BuildContext context, Duration normal) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : normal;

  static AnimationStyle menu(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 400),
          curve: Curves.easeInOut,
          reverseCurve: Curves.easeInOut,
        );

  static AnimationStyle sheet(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 450),
          reverseDuration: Duration(milliseconds: 390),
        );

  static AnimationStyle dialog(BuildContext context) =>
      MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(
          duration: Duration(milliseconds: 340),
          curve: Curves.easeOut,
          reverseCurve: Curves.easeInOut,
        );

  static Widget press(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) {
    final down = states.contains(WidgetState.pressed);
    return AnimatedScale(
      scale: down && !MediaQuery.disableAnimationsOf(context) ? .96 : 1,
      duration: duration(
        context,
        down ? const Duration(milliseconds: 100) : control,
      ),
      curve: Curves.easeOutCubic,
      child: child,
    );
  }

  static const button = ButtonStyle(
    animationDuration: control,
    foregroundBuilder: press,
  );
}

/// Share one instance per scrollable so opening a second panel cancels
/// any pending scroll for the first.
class ExpansionScroll {
  // Let the tile finish growing so the scroll range includes its new content.
  // A second tap or a user scroll takes precedence over automatic movement.
  int _expansion = 0;

  Future<void> reveal(BuildContext panel, bool open) async {
    final ticket = ++_expansion;
    if (!open) return;
    final position = Scrollable.of(panel).position;
    final before = position.pixels;
    final duration = AppMotion.duration(panel, AppMotion.control);
    await Future<void>.delayed(AppMotion.duration(panel, AppMotion.expand));
    await WidgetsBinding.instance.endOfFrame;
    if (!panel.mounted ||
        ticket != _expansion ||
        position.pixels != before ||
        position.isScrollingNotifier.value) {
      return;
    }
    final tall = panel.size!.height > position.viewportDimension;
    await Scrollable.ensureVisible(
      panel,
      alignmentPolicy: tall
          ? ScrollPositionAlignmentPolicy.explicit
          : ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
      duration: duration,
      curve: Curves.easeOutCubic,
    );
  }
}

/// Skip layout animation entirely for reduced motion. AnimatedSize with a
/// zero duration can synchronously mark itself dirty during layout.
class MotionSize extends StatelessWidget {
  const MotionSize({
    super.key,
    required this.child,
    this.duration = AppMotion.expand,
    this.alignment = Alignment.center,
  });
  final Widget child;
  final Duration duration;
  final Alignment alignment;

  @override
  Widget build(BuildContext context) => MediaQuery.disableAnimationsOf(context)
      ? child
      : AnimatedSize(
          duration: duration,
          curve: AppMotion.ease,
          alignment: alignment,
          child: child,
        );
}

/// Keep a single subtree while reversing a disclosure mid-gesture. Hidden
/// rows don't build their cue lists, and closing actions can't be tapped.
class MotionReveal extends StatelessWidget {
  const MotionReveal({super.key, required this.open, required this.child});
  final bool open;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: AppMotion.duration(context, AppMotion.expand),
    curve: AppMotion.ease,
    tween: Tween(end: open ? 1.0 : 0.0),
    child: child,
    builder: (_, amount, content) {
      if (amount == 0) return const SizedBox.shrink();
      return ClipRect(
        child: Align(
          alignment: Alignment.topCenter,
          heightFactor: amount,
          child: IgnorePointer(
            ignoring: !open,
            child: ExcludeSemantics(
              excluding: !open,
              child: Opacity(opacity: amount, child: content),
            ),
          ),
        ),
      );
    },
  );
}

/// Only a changed identity starts a transition. A clock tick can update the
/// contents in place without restarting the animation.
class MotionSwap extends StatelessWidget {
  const MotionSwap(
    this.value, {
    super.key,
    required this.child,
    this.panel = false,
  });
  final Object? value;
  final Widget child;
  final bool panel;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return AnimatedSwitcher(
      duration: panel ? AppMotion.section : AppMotion.control,
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      transitionBuilder: panel
          ? _panel
          : AnimatedSwitcher.defaultTransitionBuilder,
      layoutBuilder: (current, previous) => _layout(
        current,
        previous,
        panel ? Alignment.topCenter : Alignment.center,
      ),
      child: KeyedSubtree(key: ValueKey(value), child: child),
    );
  }

  static Widget _panel(Widget child, Animation<double> animation) =>
      FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, .035),
            end: Offset.zero,
          ).animate(animation),
          child: child,
        ),
      );

  // Retain only the immediate predecessor on rapid taps. Never route input
  // to an outgoing button or expose two menus to VoiceOver.
  static Widget _layout(
    Widget? current,
    List<Widget> previous,
    Alignment alignment,
  ) => Stack(
    alignment: alignment,
    children: [
      if (previous.isNotEmpty) _layer(previous.last, outgoing: true),
      if (current != null) _layer(current, outgoing: false),
    ],
  );

  static Widget _layer(Widget content, {required bool outgoing}) =>
      IgnorePointer(
        key: content.key,
        ignoring: outgoing,
        child: ExcludeSemantics(excluding: outgoing, child: content),
      );
}
