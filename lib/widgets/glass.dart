import 'dart:io';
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

/// WhatsApp-for-iPhone inspired palette that follows light / dark.
class KColors {
  static bool dark(BuildContext c) => Theme.of(c).brightness == Brightness.dark;
  static Color bubbleOut(BuildContext c) =>
      dark(c) ? const Color(0xFF005C4B) : const Color(0xFFD9FDD3);
  static Color bubbleIn(BuildContext c) =>
      dark(c) ? const Color(0xFF202C33) : Colors.white;
  static Color bubbleText(BuildContext c) =>
      dark(c) ? const Color(0xFFE9EDEF) : const Color(0xFF111B21);
  static Color chatBg(BuildContext c) =>
      dark(c) ? const Color(0xFF0B141A) : const Color(0xFFEFEAE2);
  static Color grouped(BuildContext c) =>
      dark(c) ? const Color(0xFF0B141A) : const Color(0xFFF2F2F7);
  static Color card(BuildContext c) =>
      dark(c) ? const Color(0xFF1F2C34) : Colors.white;
  static Color bar(BuildContext c) =>
      dark(c) ? const Color(0xFF1F2C34) : const Color(0xFFF7F7F7);
  static Color sep(BuildContext c) =>
      dark(c) ? const Color(0x33FFFFFF) : const Color(0x1F000000);
  static Color sub(BuildContext c) =>
      dark(c) ? const Color(0xFF8696A0) : const Color(0xFF667781);
  static Color field(BuildContext c) =>
      dark(c) ? const Color(0xFF202C33) : const Color(0xFFF0F2F5);
  static const readTick = Color(0xFF53BDEB);
}

const List<List<Color>> kWallpaperPresets = [
  [Color(0xFFD9E4DD), Color(0xFFB7D3C6)],
  [Color(0xFFE3E7F4), Color(0xFFC7D2F0)],
  [Color(0xFFF4E4E4), Color(0xFFEBC6C6)],
  [Color(0xFFF2EBD8), Color(0xFFE5D6AE)],
  [Color(0xFF1F2A44), Color(0xFF0F1626)],
  [Color(0xFF1C1C1C), Color(0xFF000000)],
];

/// Chat background: default colour, a gradient preset, or the user's own photo.
class ChatWallpaper extends StatelessWidget {
  const ChatWallpaper({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final w = KayfyPreferences.instance.wallpaper;
    Widget bg = ColoredBox(color: KColors.chatBg(context), child: const SizedBox.expand());
    if (w.startsWith('preset:')) {
      final i = int.tryParse(w.substring(7)) ?? 0;
      if (i >= 0 && i < kWallpaperPresets.length) {
        bg = DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: kWallpaperPresets[i]),
          ),
          child: const SizedBox.expand(),
        );
      }
    } else if (w.isNotEmpty && File(w).existsSync()) {
      bg = Image.file(File(w), fit: BoxFit.cover, width: double.infinity, height: double.infinity);
    }
    return Stack(children: [Positioned.fill(child: bg), Positioned.fill(child: child)]);
  }
}

/// Plain grouped card (kept under the old name so existing screens keep working).
class Glass extends StatelessWidget {
  const Glass({
    super.key,
    required this.child,
    this.radius = 12,
    this.padding,
    this.blur = 0,
    this.opacity,
  });
  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double blur;
  final double? opacity;

  @override
  Widget build(BuildContext context) => Container(
        padding: padding,
        decoration: BoxDecoration(
          color: KColors.card(context),
          borderRadius: BorderRadius.circular(radius),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      );
}

class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

PreferredSizeWidget glassAppBar(BuildContext context,
        {Widget? title, List<Widget>? actions, Widget? leading}) =>
    AppBar(title: title, actions: actions, leading: leading);

class GlassScaffold extends StatelessWidget {
  const GlassScaffold({
    super.key,
    this.appBar,
    required this.body,
    this.floatingActionButton,
    this.grouped = false,
  });
  final PreferredSizeWidget? appBar;
  final Widget body;
  final Widget? floatingActionButton;
  final bool grouped;

  @override
  Widget build(BuildContext context) {
    final dark = KColors.dark(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: grouped ? KColors.grouped(context) : null,
        appBar: appBar,
        body: body,
        floatingActionButton: floatingActionButton,
      ),
    );
  }
}

/// iOS "inset grouped" section: optional header + rounded card with separators.
class KSection extends StatelessWidget {
  const KSection({super.key, this.title, required this.children, this.footer});
  final String? title;
  final List<Widget> children;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i != children.length - 1) {
        rows.add(Divider(height: .5, indent: 56, color: KColors.sep(context)));
      }
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 22),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
            child: Text(title!.toUpperCase(),
                style: TextStyle(fontSize: 12, color: KColors.sub(context))),
          ),
        Glass(radius: 12, child: Column(children: rows)),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
            child: Text(footer!, style: TextStyle(fontSize: 12, color: KColors.sub(context))),
          ),
      ]),
    );
  }
}

class KRow extends StatelessWidget {
  const KRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.color,
    this.destructive = false,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? color;
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final c = destructive ? Colors.red : (color ?? Theme.of(context).colorScheme.primary);
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(7)),
        child: Icon(icon, size: 18, color: Colors.white),
      ),
      title: Text(title, style: TextStyle(color: destructive ? Colors.red : null)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: trailing,
      minLeadingWidth: 30,
    );
  }
}
