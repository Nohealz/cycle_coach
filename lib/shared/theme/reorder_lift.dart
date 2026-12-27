import 'package:flutter/material.dart';
import 'app_theme.dart';

/// Shared lift for the pressed handle and the row that follows a drag.
class ReorderLift extends StatelessWidget {
  static Widget proxy(
    Widget child,
    Animation<double> animation, {
    required Color accent,
    required Key key,
  }) => AnimatedBuilder(
    animation: animation,
    builder: (_, child) => ReorderLift(
      key: key,
      accent: accent,
      amount: Curves.easeOutBack.transform(animation.value),
      child: child!,
    ),
    child: child,
  );

  const ReorderLift({
    super.key,
    required this.accent,
    required this.amount,
    required this.child,
  });

  final Color accent;
  final double amount;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final reduce = MediaQuery.disableAnimationsOf(context);
    final lift = reduce ? (amount > 0 ? 1.0 : 0.0) : amount;
    final tint = lift.clamp(0.0, 1.0);
    return Transform.scale(
      scale: reduce ? 1 : 1 + .035 * lift,
      child: Material(
        animationDuration: Duration.zero,
        elevation: 14 * lift,
        shadowColor: Colors.black,
        color: lift == 0
            ? Colors.transparent
            : Color.alphaBlend(accent.withValues(alpha: .10 * tint), panel),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: accent.withValues(alpha: .85 * tint),
            width: 1.5,
          ),
        ),
        child: child,
      ),
    );
  }
}
