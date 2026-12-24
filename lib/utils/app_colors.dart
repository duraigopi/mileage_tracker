import 'package:flutter/material.dart';

/// Theme-aware colors that adapt to light/dark mode
class AppColors {
  final BuildContext _context;
  AppColors.of(this._context);

  bool get _isDark => Theme.of(_context).brightness == Brightness.dark;

  // Brand accent (matches the light/dark colorSchemeSeed in main.dart)
  Color get accent => _isDark ? const Color(0xFF4CAF50) : const Color(0xFF1B5E20);

  /// [base] made lighter or darker, keeping its hue, until text and icons in
  /// it are readable (4.5:1) on a card — including on a card area tinted with
  /// the same colour. Use this for any fixed colour that carries meaning.
  Color ink(Color base) {
    final surface = _isDark ? card : const Color(0xFFF5F5F5);
    final background = Color.alphaBlend(base.withValues(alpha: 0.15), surface).computeLuminance();
    var hsl = HSLColor.fromColor(base);
    while (hsl.lightness > 0 && hsl.lightness < 1) {
      final own = hsl.toColor().computeLuminance();
      final (hi, lo) = own > background ? (own, background) : (background, own);
      if ((hi + 0.05) / (lo + 0.05) >= 4.5) break;
      hsl = hsl.withLightness((hsl.lightness + (_isDark ? 0.02 : -0.02)).clamp(0.0, 1.0));
    }
    return hsl.toColor();
  }

  // Card & surface backgrounds
  Color get card => _isDark ? const Color(0xFF1E1E1E) : Colors.white;
  Color get surface => _isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade50;
  Color get surfaceLight => _isDark ? const Color(0xFF333333) : Colors.grey.shade100;

  // Text colors
  Color get textPrimary => _isDark ? Colors.white : Colors.grey.shade800;
  Color get textSecondary => _isDark ? Colors.grey.shade300 : Colors.grey.shade700;
  Color get textTertiary => _isDark ? Colors.grey.shade500 : const Color(0xFF6E6E6E);
  Color get textHint => _isDark ? Colors.grey.shade500 : const Color(0xFF6E6E6E);

  // Borders & dividers
  Color get border => _isDark ? Colors.grey.shade700 : Colors.grey.shade200;
  Color get divider => _isDark ? Colors.grey.shade700 : Colors.grey.shade100;

  // Shadows (no shadow in dark mode)
  List<BoxShadow> get cardShadow => _isDark
      ? []
      : [BoxShadow(color: Colors.black.withValues(alpha: 0.04), blurRadius: 10, offset: const Offset(0, 2))];

  // Chart grid
  Color get chartGrid => _isDark ? Colors.grey.shade800 : Colors.grey.shade100;

  // Close button
  Color get closeButtonBg => _isDark ? Colors.grey.shade800 : Colors.grey.shade100;
  Color get closeButtonIcon => _isDark ? Colors.grey.shade300 : Colors.grey.shade700;

  // Progress bar background
  Color get progressBg => _isDark ? Colors.grey.shade800 : Colors.grey.shade100;

  // Autocomplete dropdown
  Color get dropdownBg => _isDark ? const Color(0xFF2C2C2C) : Colors.white;

  // Category chip unselected
  Color get chipBg => _isDark ? const Color(0xFF2C2C2C) : Colors.grey.shade50;
  Color get chipBorder => _isDark ? Colors.grey.shade600 : Colors.grey.shade200;

  // Service reminder
  Color get reminderBg => _isDark ? const Color(0xFF3E2723) : const Color(0xFFFFF3E0);
  Color get reminderBorder => _isDark ? const Color(0xFFE65100) : const Color(0xFFFFCC02);

  Color get reminderText => _isDark ? const Color(0xFFFFB74D) : const Color(0xFFBF360C);

  // Fuel quantity card
  Color get fuelCalcBg => _isDark ? const Color(0xFF18301A) : const Color(0xFFF1F8E9);
  Color get fuelCalcBorder => _isDark ? const Color(0xFF388E3C) : const Color(0xFFC5E1A5);

  // Error card
  Color get errorBg => _isDark ? const Color(0xFF3E1111) : Colors.red.shade50;
  Color get errorBorder => _isDark ? Colors.red.shade700 : Colors.red.shade200;

  // Full reading card
  Color get successBg => _isDark ? const Color(0xFF18301A) : const Color(0xFFE8F5E9);
  Color get successBorder => _isDark ? const Color(0xFF388E3C) : const Color(0xFFA5D6A7);

  // Fuel total cost card
  Color get fuelCostBg => _isDark ? const Color(0xFF3E2C1B) : const Color(0xFFFFF3E0);
}
