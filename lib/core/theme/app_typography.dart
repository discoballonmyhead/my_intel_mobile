import 'package:material_ui/material_ui.dart';
import 'package:google_fonts/google_fonts.dart';

/// Inter everywhere. Only encryption safety numbers use a monospace font, so
/// their digits line up for comparison.
class AppTypography {
  const AppTypography._();

  static TextTheme textTheme(Color text, Color muted) {
    final base = GoogleFonts.interTextTheme();
    return base.copyWith(
      displayLarge: base.displayLarge?.copyWith(color: text, fontWeight: FontWeight.w600),
      headlineLarge: base.headlineLarge?.copyWith(color: text, fontWeight: FontWeight.w600, height: 1.2),
      headlineMedium: base.headlineMedium?.copyWith(color: text, fontWeight: FontWeight.w600, height: 1.25),
      headlineSmall: base.headlineSmall?.copyWith(color: text, fontWeight: FontWeight.w600, height: 1.3),
      titleLarge: base.titleLarge?.copyWith(color: text, fontWeight: FontWeight.w600),
      titleMedium: base.titleMedium?.copyWith(color: text, fontWeight: FontWeight.w500),
      titleSmall: base.titleSmall?.copyWith(color: text, fontWeight: FontWeight.w500),
      bodyLarge: base.bodyLarge?.copyWith(color: text, height: 1.5),
      bodyMedium: base.bodyMedium?.copyWith(color: text, height: 1.5),
      bodySmall: base.bodySmall?.copyWith(color: muted, height: 1.4),
      labelLarge: base.labelLarge?.copyWith(color: text, fontWeight: FontWeight.w500),
      labelMedium: base.labelMedium?.copyWith(color: muted),
      labelSmall: base.labelSmall?.copyWith(color: muted),
    );
  }

  /// Labels under the bottom bar and side rail icons: Inter, like the posts.
  /// The tab you're on is a little bolder as well as accent-coloured.
  static TextStyle navLabel({
    required Color color,
    required bool selected,
    double size = 12,
  }) {
    return GoogleFonts.inter(
      fontSize: size,
      fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      color: color,
    );
  }

  /// Small labels: tags, roles, counters, times. Inter, like the rest of the
  /// app. (These used to be JetBrains Mono; the sizes callers pass are the old
  /// mono sizes, so they're nudged up here to read the same as before.)
  /// Capitals get a little tracking; normal text gets none.
  static TextStyle label({
    double size = 11,
    FontWeight weight = FontWeight.w500,
    Color? color,
    double letterSpacing = 0,
  }) {
    return GoogleFonts.inter(
      fontSize: _labelSize(size),
      fontWeight: weight,
      color: color,
      letterSpacing: letterSpacing > 0.4 ? 0.4 : letterSpacing,
    );
  }

  static double _labelSize(double s) {
    if (s <= 8.5) return 10;
    if (s <= 9.5) return 11;
    if (s <= 11.5) return 12;
    if (s <= 12.5) return 13;
    if (s <= 13.5) return 15;
    return s;
  }
}
