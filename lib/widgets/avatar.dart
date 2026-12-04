import 'package:flutter/material.dart';

/// Profile picture with a letter / group-icon fallback.
class KAvatar extends StatelessWidget {
  const KAvatar({
    super.key,
    this.url,
    required this.name,
    this.radius = 24,
    this.group = false,
  });
  final String? url;
  final String name;
  final double radius;
  final bool group;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final hasImage = url != null && url!.isNotEmpty;
    return CircleAvatar(
      radius: radius,
      backgroundColor: scheme.primary,
      backgroundImage: hasImage ? NetworkImage(url!) : null,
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
  }
}
