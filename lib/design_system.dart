import 'dart:ui';

import 'package:flutter/material.dart';

abstract final class EucaColors {
  static const background = Color(0xFF080E1C);
  static const backgroundSoft = Color(0xFF0D1727);
  static const surface = Color(0xCC142238);
  static const surfaceStrong = Color(0xE6101B2C);
  static const border = Color(0x26D8EEFF);
  static const cyan = Color(0xFF65E6D2);
  static const teal = Color(0xFF43C8C5);
  static const violet = Color(0xFF9B83FF);
  static const text = Color(0xFFF2F6FC);
  static const secondaryText = Color(0xFFB2C0D2);
  static const subduedText = Color(0xFF7F91A9);
  static const error = Color(0xFFFF9EAA);
}

abstract final class EucaRadii {
  static const small = 10.0;
  static const medium = 16.0;
  static const large = 22.0;
}

abstract final class EucaSpace {
  static const xs = 6.0;
  static const sm = 10.0;
  static const md = 16.0;
  static const lg = 22.0;
  static const xl = 30.0;
}

ThemeData eucaTheme() {
  final colorScheme = ColorScheme.fromSeed(
    seedColor: EucaColors.cyan,
    brightness: Brightness.dark,
    surface: EucaColors.backgroundSoft,
    primary: EucaColors.cyan,
    secondary: EucaColors.violet,
    error: EucaColors.error,
  );
  return ThemeData(
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: EucaColors.background,
    fontFamily: 'Segoe UI',
    useMaterial3: true,
    dividerColor: EucaColors.border,
    textTheme: const TextTheme(
      headlineMedium: TextStyle(
        color: EucaColors.text,
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
      ),
      titleLarge: TextStyle(
        color: EucaColors.text,
        fontSize: 20,
        fontWeight: FontWeight.w700,
      ),
      titleMedium: TextStyle(
        color: EucaColors.text,
        fontSize: 15,
        fontWeight: FontWeight.w600,
      ),
      bodyMedium: TextStyle(color: EucaColors.secondaryText, fontSize: 13),
      bodySmall: TextStyle(color: EucaColors.subduedText, fontSize: 11),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: EucaColors.cyan,
        foregroundColor: EucaColors.background,
        textStyle: const TextStyle(fontWeight: FontWeight.w600),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EucaRadii.small),
        ),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: EucaColors.surface,
      hintStyle: const TextStyle(color: EucaColors.subduedText),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(EucaRadii.small),
        borderSide: const BorderSide(color: EucaColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(EucaRadii.small),
        borderSide: const BorderSide(color: EucaColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(EucaRadii.small),
        borderSide: const BorderSide(color: EucaColors.cyan),
      ),
    ),
  );
}

class AuroraSurface extends StatelessWidget {
  const AuroraSurface({
    required this.child,
    this.radius = EucaRadii.medium,
    this.padding,
    this.color = EucaColors.surface,
    this.blur = 8,
    this.borderColor = EucaColors.border,
    super.key,
  });

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final Color color;
  final double blur;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(radius),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                color,
                EucaColors.backgroundSoft.withValues(alpha: 0.78),
              ],
            ),
            borderRadius: BorderRadius.circular(radius),
            border: Border.all(color: borderColor),
          ),
          child: child,
        ),
      ),
    );
  }
}

class AuroraSectionHeading extends StatelessWidget {
  const AuroraSectionHeading({
    required this.title,
    this.subtitle,
    this.trailing,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: Theme.of(context).textTheme.titleLarge),
              if (subtitle != null) ...[
                const SizedBox(height: EucaSpace.xs),
                Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
              ],
            ],
          ),
        ),
        ?trailing,
      ],
    );
  }
}
