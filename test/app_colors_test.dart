import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mileage_app/utils/app_colors.dart';

double contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return ((x > y ? x : y) + 0.05) / ((x > y ? y : x) + 0.05);
}

void main() {
  // Every fixed colour the screens pass to ink()
  const accents = [
    0xFF1B5E20, 0xFF388E3C, 0xFF2196F3, 0xFF1976D2, 0xFF0288D1, 0xFFFF6D00, 0xFFE65100, 0xFFFFA000,
    0xFFD32F2F, 0xFFF44336, 0xFF4CAF50, 0xFF7B1FA2, 0xFF9C27B0, 0xFF7C4DFF, 0xFF00897B, 0xFF6D4C41,
    0xFF8D6E63, 0xFF757575,
  ];

  for (final brightness in Brightness.values) {
    testWidgets('colours are readable in ${brightness.name} mode', (t) async {
      late AppColors c;
      await t.pumpWidget(Theme(
        data: ThemeData(brightness: brightness),
        child: Builder(builder: (context) {
          c = AppColors.of(context);
          return const SizedBox();
        }),
      ));

      for (final value in accents) {
        final base = Color(value);
        final tinted = Color.alphaBlend(base.withValues(alpha: 0.15), c.card);
        expect(contrast(c.ink(base), c.card), greaterThanOrEqualTo(4.5), reason: '$base on a card');
        expect(contrast(c.ink(base), tinted), greaterThanOrEqualTo(4.5), reason: '$base on its tint');
      }

      final page = brightness == Brightness.dark ? const Color(0xFF121212) : const Color(0xFFF5F5F5);
      for (final text in [c.textPrimary, c.textSecondary, c.textTertiary, c.textHint, c.accent]) {
        expect(contrast(text, c.card), greaterThanOrEqualTo(4.5), reason: '$text on a card');
        expect(contrast(text, page), greaterThanOrEqualTo(4.5), reason: '$text on the page');
      }

      expect(contrast(c.reminderText, c.reminderBg), greaterThanOrEqualTo(4.5));
      expect(contrast(c.textSecondary, c.reminderBg), greaterThanOrEqualTo(4.5));
      expect(contrast(c.ink(const Color(0xFF388E3C)), c.successBg), greaterThanOrEqualTo(4.5));
      expect(contrast(c.ink(const Color(0xFF388E3C)), c.fuelCalcBg), greaterThanOrEqualTo(4.5));
      expect(contrast(c.ink(Colors.red), c.errorBg), greaterThanOrEqualTo(4.5));
    });
  }
}
