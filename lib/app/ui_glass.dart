import 'dart:ui';

import 'package:material_ui/material_ui.dart';

/// Apple Music 風の浮遊透過ガラス（Frosted Glass）サーフェス。
class FrostedGlassSurface extends StatelessWidget {
  const FrostedGlassSurface({
    super.key,
    required this.child,
    required this.borderRadius,
    this.blurSigma = 22.0,
    this.tintColor,
    this.borderColor,
    this.lowPowerMode = false,
    this.boxShadow,
    this.padding,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final double blurSigma;
  final Color? tintColor;
  final Color? borderColor;
  final bool lowPowerMode;
  final List<BoxShadow>? boxShadow;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) {
    final effectiveTint =
        tintColor ??
        const Color(0xFF16161E).withValues(alpha: lowPowerMode ? 0.92 : 0.72);
    final effectiveBorder = borderColor ?? Colors.white.withValues(alpha: 0.14);

    final surfaceContent = Material(
      type: MaterialType.transparency,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: effectiveTint,
          borderRadius: borderRadius,
          border: Border.all(color: effectiveBorder, width: 0.8),
        ),
        child: Padding(padding: padding ?? EdgeInsets.zero, child: child),
      ),
    );

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow:
            boxShadow ??
            [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.40),
                blurRadius: 24,
                offset: const Offset(0, 10),
              ),
            ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: lowPowerMode
            ? surfaceContent
            : BackdropFilter(
                filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
                child: surfaceContent,
              ),
      ),
    );
  }
}
