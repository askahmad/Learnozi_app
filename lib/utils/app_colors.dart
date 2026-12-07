import 'package:flutter/material.dart';

/// Centralized Design System Colors for Learnozi
class AppColors {
  // Primary Palette (Indigo)
  static const Color primary = Color(0xFF0B6B4F);
  static const Color primaryLight = Color(0xFF3FA37F);
  static const Color primaryDark = Color(0xFF08513C);
  static const Color primarySoft = Color(0xFFE3F1EA);
  static const Color primaryBorder = Color(0xFFB9DCC9);

  // Learnozi "Deep Ink & Lime" signature colors
  static const Color ink = Color(0xFF0F1A16);
  static const Color inkSoft = Color(0xFF1C2A24);
  static const Color inkLine = Color(0xFF33433C);
  static const Color lime = Color(0xFFCDEB62);
  static const Color limeSoft = Color(0xFFEEF6D2);
  static const Color limeDeep = Color(0xFF33450A);
  static const Color ember = Color(0xFFA33A0A);
  static const Color emberSoft = Color(0xFFFFF1E8);
  static const Color navy = Color(0xFF2A4A85);
  static const Color navySoft = Color(0xFFE8EEF8);
  static const Color paper = Color(0xFFF4F5F2);
  static const Color line = Color(0xFFDDE1DB);

  // Secondary Palette (Violet / Purple)
  static const Color secondary = Color(0xFF0F1A16);
  static const Color secondaryLight = Color(0xFF33403B);
  static const Color secondarySoft = Color(0xFFEEF0EC);
  static const Color secondaryBorder = Color(0xFFDDE1DB);

  // Accent & Functional Highlights
  static const Color accentCyan = Color(0xFF06B6D4);
  static const Color accentCyanSoft = Color(0xFFECFEFF);
  static const Color streakOrange = Color(0xFFC2410C);
  static const Color streakOrangeLight = Color(0xFFF97316);
  static const Color streakOrangeSoft = Color(0xFFFFF1E8);

  // Semantic Feedback Colors
  static const Color success = Color(0xFF10B981);
  static const Color successDark = Color(0xFF059669);
  static const Color successSoft = Color(0xFFECFDF5);
  static const Color successBorder = Color(0xFFA7F3D0);

  static const Color warning = Color(0xFFF59E0B);
  static const Color warningDark = Color(0xFFD97706);
  static const Color warningSoft = Color(0xFFFFFBEB);
  static const Color warningBorder = Color(0xFFFDE68A);

  static const Color error = Color(0xFFEF4444);
  static const Color errorDark = Color(0xFFDC2626);
  static const Color errorSoft = Color(0xFFFEF2F2);
  static const Color errorBorder = Color(0xFFFECACA);

  static const Color info = Color(0xFF0284C7);
  static const Color infoSoft = Color(0xFFF0F9FF);

  // Neutral Color Scale (Slate)
  static const Color textPrimary = Color(0xFF0F1A16);
  static const Color textSecondary = Color(0xFF4A5752);
  static const Color textMuted = Color(0xFF5B6762);
  static const Color textPlaceholder = Color(0xFF8A9590);

  static const Color background = Color(0xFFF4F5F2);
  static const Color surface = Colors.white;
  static const Color surfaceElevated = Color(0xFFEEF0EC);
  static const Color border = Color(0xFFE3E6E1);
  static const Color borderLight = Color(0xFFEEF0EC);

  // Dark Theme Palette
  static const Color darkBackground = Color(0xFF0A120F);
  static const Color darkSurface = Color(0xFF15211C);
  static const Color darkSurfaceElevated = Color(0xFF1C2A24);
  static const Color darkBorder = Color(0xFF26352E);
  static const Color darkTextPrimary = Color(0xFFF4F5F2);
  static const Color darkTextSecondary = Color(0xFFB7C2BD);
  static const Color darkTextMuted = Color(0xFF8A9A93);

  // Signature Gradients
  static const LinearGradient primaryGradient = LinearGradient(
    colors: [Color(0xFF0F1A16), Color(0xFF1C2A24)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient fireStreakGradient = LinearGradient(
    colors: [Color(0xFFC2410C), Color(0xFFC2410C)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient tealGradient = LinearGradient(
    colors: [Color(0xFF0B6B4F), Color(0xFF0B6B4F)],
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
  );

  static const LinearGradient cardGlowGradient = LinearGradient(
    colors: [Colors.white, Colors.white],
    begin: Alignment.topCenter,
    end: Alignment.bottomCenter,
  );

  // Soft Ambient Shadows
  static List<BoxShadow> get cardShadow => [
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.0),
          blurRadius: 16,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.0),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ];

  static List<BoxShadow> get elevatedShadow => [
        BoxShadow(
          color: const Color(0xFF0F172A).withValues(alpha: 0.08),
          blurRadius: 24,
          offset: const Offset(0, 8),
        ),
      ];

  static List<BoxShadow> primaryGlow(Color color) => [
        BoxShadow(
          color: color.withValues(alpha: 0.35),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ];
}

