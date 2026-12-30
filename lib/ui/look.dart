import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The colors of the page, light and dark.
class Look extends ThemeExtension<Look> {
  const Look({
    required this.page,
    required this.text,
    required this.soft,
    required this.chip,
    required this.line,
    required this.sheet,
    required this.card,
    required this.link,
  });
  final Color page, text, soft, chip, line, sheet, card, link;

  static const light = Look(
    page: Colors.white,
    text: Color(0xFF0F0F0F),
    soft: Color(0xFF606060),
    chip: Color(0xFFF2F2F2),
    line: Color(0xFFE5E5E5),
    sheet: Colors.white,
    card: Color(0xFFF2F2F2),
    link: Color(0xFF065FD4),
  );
  static const dark = Look(
    page: Color(0xFF0F0F0F),
    text: Color(0xFFF1F1F1),
    soft: Color(0xFFAAAAAA),
    chip: Color(0xFF272727),
    line: Color(0xFF2B2B2B),
    sheet: Color(0xFF212121),
    card: Color(0xFF212121),
    link: Color(0xFF3EA6FF),
  );

  static Look of(BuildContext context) => Theme.of(context).extension<Look>()!;

  @override
  Look copyWith() => this;
  @override
  Look lerp(Look? other, double t) => t < 0.5 ? this : other ?? this;
}

const red = Color(0xFFFF0033);

ThemeData themeOf(Brightness b) {
  final l = b == Brightness.dark ? Look.dark : Look.light;
  final scheme = ColorScheme.fromSeed(seedColor: red, brightness: b).copyWith(
    primary: l.text,
    onPrimary: l.page,
    surface: l.page,
    onSurface: l.text,
    onSurfaceVariant: l.soft,
    surfaceContainerHigh: l.sheet,
    surfaceContainer: l.sheet,
    outline: l.soft,
    outlineVariant: l.line,
  );
  return ThemeData(
    colorScheme: scheme,
    scaffoldBackgroundColor: l.page,
    extensions: [l],
    splashFactory: InkSparkle.splashFactory,
    appBarTheme: AppBarTheme(
      backgroundColor: l.page,
      foregroundColor: l.text,
      elevation: 0,
      scrolledUnderElevation: 0,
      toolbarHeight: 48,
      titleSpacing: 0,
      titleTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 18, fontWeight: FontWeight.w500, color: l.text),
      systemOverlayStyle: overlay(b),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: l.sheet,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      titleTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 18, fontWeight: FontWeight.w500, color: l.text),
      contentTextStyle: TextStyle(fontFamily: 'Roboto', fontSize: 14, height: 1.45, color: l.soft),
    ),
    textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: l.link)),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Colors.white : null),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.link : l.chip),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? l.link : l.soft),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: l.soft),
    tabBarTheme: TabBarThemeData(
      labelColor: l.text,
      unselectedLabelColor: l.soft,
      indicatorColor: l.text,
      dividerColor: l.line,
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      unselectedLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
    ),
  );
}

SystemUiOverlayStyle overlay(Brightness page) {
  final on = page == Brightness.dark ? Brightness.light : Brightness.dark;
  return SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: on,
    statusBarBrightness: page,
    systemNavigationBarColor: page == Brightness.dark ? Look.dark.page : Look.light.page,
    systemNavigationBarIconBrightness: on,
    systemNavigationBarContrastEnforced: false,
  );
}

/// "12:03", "1:02:03"
String clockOf(Duration d) {
  final s = d.isNegative ? 0 : d.inSeconds;
  String two(int n) => '$n'.padLeft(2, '0');
  return s >= 3600 ? '${s ~/ 3600}:${two(s ~/ 60 % 60)}:${two(s % 60)}' : '${s ~/ 60}:${two(s % 60)}';
}

/// This app's own sign: a play button cut from a ring, in its own colors.
class Sign extends StatelessWidget {
  const Sign({super.key, this.size = 28});
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size.square(size), painter: const _SignPainter());
}

class _SignPainter extends CustomPainter {
  const _SignPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final paint = Paint()
      ..shader = const LinearGradient(
        colors: [Color(0xFFFF7A45), Color(0xFF7C3AED)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ).createShader(Offset.zero & size);
    canvas.drawRRect(RRect.fromRectAndRadius(Offset.zero & size, Radius.circular(s * 0.3)), paint);
    final white = Paint()..color = Colors.white;
    canvas.drawPath(_tri(s, 0.30, 0.27, 0.46), white..color = Colors.white.withValues(alpha: 0.5));
    canvas.drawPath(_tri(s, 0.42, 0.27, 0.46), white..color = Colors.white);
  }

  static Path _tri(double s, double x, double y, double h) => Path()
    ..moveTo(s * x, s * y)
    ..lineTo(s * (x + h * 0.82), s * (y + h / 2))
    ..lineTo(s * x, s * (y + h))
    ..close();

  @override
  bool shouldRepaint(_SignPainter old) => false;
}

/// The Shorts tab: a tall screen with a play button.
class ShortsIcon extends StatelessWidget {
  const ShortsIcon({super.key, this.filled = false, this.size = 24, this.color});
  final bool filled;
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => CustomPaint(
    size: Size.square(size),
    painter: _ShortsPainter(filled, color ?? Look.of(context).text, Look.of(context).page),
  );
}

class _ShortsPainter extends CustomPainter {
  const _ShortsPainter(this.filled, this.color, this.page);
  final bool filled;
  final Color color, page;
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    canvas
      ..save()
      ..translate(12 * s, 12 * s)
      ..rotate(0.22);
    final box = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 12.5 * s, height: 18.5 * s),
      Radius.circular(4.5 * s),
    );
    canvas.drawRRect(
      box,
      Paint()
        ..color = color
        ..style = filled ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeWidth = 1.6 * s,
    );
    canvas
      ..rotate(-0.22)
      ..drawPath(
        Path()
          ..moveTo(-2 * s, -3.2 * s)
          ..lineTo(3.4 * s, 0)
          ..lineTo(-2 * s, 3.2 * s)
          ..close(),
        Paint()..color = filled ? page : color,
      )
      ..restore();
  }

  @override
  bool shouldRepaint(_ShortsPainter old) => old.filled != filled || old.color != color || old.page != page;
}
