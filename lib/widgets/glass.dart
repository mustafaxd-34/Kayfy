import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../app_preferences.dart';

String fmtTime(DateTime d) =>
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

String fmtDay(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return tr('اليوم', 'Today');
  if (diff == 1) return tr('أمس', 'Yesterday');
  return '${d.day}/${d.month}/${d.year}';
}

class _Blob extends StatelessWidget {
  const _Blob(this.color, this.size);
  final Color color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      );
}

/// Soft gradient + coloured blobs that the glass panels blur over.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final seed = Theme.of(context).colorScheme.primary;
    final base = dark
        ? const [Color(0xFF07130F), Color(0xFF0D2A22)]
        : const [Color(0xFFEAF5EF), Color(0xFFD7EBE2)];
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Stack(children: [
      Positioned.fill(
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topLeft, end: Alignment.bottomRight, colors: base),
          ),
        ),
      ),
      Positioned(top: -80, right: -60, child: _Blob(seed.withValues(alpha: dark ? .6 : .4), 300)),
      Positioned(
          bottom: -110,
          left: -80,
          child: _Blob(Color.lerp(seed, Colors.cyan, .5)!.withValues(alpha: dark ? .45 : .32), 340)),
      Positioned(
          top: 320,
          left: -70,
          child: _Blob(Color.lerp(seed, Colors.purple, .5)!.withValues(alpha: dark ? .35 : .22), 240)),
      Positioned.fill(child: child),
    ]));
  }
}

/// Frosted-glass panel.
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 22,
    this.padding,
    this.blur = 18,
    this.opacity,
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double blur;
  final double? opacity;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final r = BorderRadius.circular(radius);
    return ClipRRect(
      borderRadius: r,
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: Container(
          padding: padding,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: opacity ?? (dark ? .07 : .5)),
            borderRadius: r,
            border: Border.all(color: Colors.white.withValues(alpha: dark ? .14 : .75)),
          ),
          child: child,
        ),
      ),
    );
  }
}

PreferredSizeWidget glassAppBar(BuildContext context,
    {Widget? title, List<Widget>? actions, Widget? leading}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return AppBar(
    title: title,
    actions: actions,
    leading: leading,
    flexibleSpace: ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: Container(color: Colors.white.withValues(alpha: dark ? .05 : .35)),
      ),
    ),
  );
}

class GlassScaffold extends StatelessWidget {
  const GlassScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.floatingActionButton,
  });
  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? floatingActionButton;

  @override
  Widget build(BuildContext context) => GlassBackground(
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: appBar,
          body: body,
          floatingActionButton: floatingActionButton,
        ),
      );
}
