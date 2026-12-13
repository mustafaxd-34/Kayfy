import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../services/media_service.dart';

/// Picture from private chat storage, cached on the device (works offline once seen).
class StorageImage extends StatelessWidget {
  const StorageImage(
    this.path, {
    super.key,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
  });
  final String path;
  final double? width;
  final double? height;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    final placeholder = SizedBox(
      width: width,
      height: height ?? 120,
      child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
    );
    return FutureBuilder<String>(
      future: MediaService.url(path),
      builder: (context, s) {
        if (!s.hasData) return placeholder;
        return CachedNetworkImage(
          imageUrl: s.data!,
          cacheKey: path,
          width: width,
          height: height,
          fit: fit,
          placeholder: (_, __) => placeholder,
          errorWidget: (_, __, ___) => SizedBox(
            width: width,
            height: height ?? 100,
            child: const Icon(Icons.broken_image_outlined),
          ),
        );
      },
    );
  }
}
