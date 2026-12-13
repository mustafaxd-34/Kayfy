import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Profile picture (cached on the device) with a letter / group-icon fallback.
/// [framed] adds the decorative ring used on profile pages.
class KAvatar extends StatelessWidget {
  const KAvatar({
    super.key,
    this.url,
    required this.name,
    this.radius = 24,
    this.group = false,
    this.framed = false,
  });
  final String? url;
  final String name;
  final double radius;
  final bool group;
  final bool framed;

  /// Cached image provider for a URL (for full-screen viewers).
  ImageProvider imageProvider(String u) => CachedNetworkImageProvider(u);

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasImage = url != null && url!.isNotEmpty;
    final avatar = CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primary,
      backgroundImage: hasImage ? CachedNetworkImageProvider(url!) : null,
      onBackgroundImageError: hasImage ? (_, __) {} : null,
      child: hasImage
          ? null
          : group
              ? Icon(Icons.groups_rounded, color: scheme.onPrimary, size: radius)
              : Text(
                  name.trim().isEmpty ? 'K' : name.trim().characters.first.toUpperCase(),
                  style: TextStyle(
                      color: scheme.onPrimary,
                      fontWeight: FontWeight.bold,
                      fontSize: radius * .8),
                ),
    );
    if (!framed) return avatar;
    final accent = scheme.primary;
    return Container(
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: SweepGradient(colors: [
          accent,
          Color.lerp(accent, Colors.white, .55)!,
          accent,
          Color.lerp(accent, Colors.black, .3)!,
          accent,
        ]),
        boxShadow: [BoxShadow(color: accent.withValues(alpha: .35), blurRadius: 16, spreadRadius: 1)],
      ),
      child: Container(
        padding: const EdgeInsets.all(3.5),
        decoration: BoxDecoration(shape: BoxShape.circle, color: Theme.of(context).scaffoldBackgroundColor),
        child: avatar,
      ),
    );
  }
}
