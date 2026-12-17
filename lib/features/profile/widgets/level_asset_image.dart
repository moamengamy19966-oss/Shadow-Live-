import 'package:flutter/material.dart';

import '../../../core/assets/shadow_asset_registry.dart';

typedef LevelAssetUriResolver = Future<Uri?> Function(String assetKey);

class LevelAssetImage extends StatelessWidget {
  const LevelAssetImage({
    super.key,
    required this.assetKey,
    required this.fallback,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.resolveUri,
  });

  final String? assetKey;
  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;
  final LevelAssetUriResolver? resolveUri;

  @override
  Widget build(BuildContext context) {
    final key = assetKey?.trim() ?? '';
    if (key.isEmpty) return fallback;

        final future = (resolveUri ?? ShadowAssetRegistry.remoteUrl)(key);
    return FutureBuilder<Uri?>(
      future: future,
      builder: (context, snapshot) {
        var uri = snapshot.data;
        if (uri == null) return fallback;
        if (!uri.hasScheme) {
          final base = Uri.parse(
            ShadowAssetRegistry.apiBase.trim().isEmpty
                ? ShadowAssetRegistry.fallbackApiBase
                : ShadowAssetRegistry.apiBase,
          );
          uri = base.resolveUri(uri);
        }
        return Image.network(
          uri.toString(),
          key: ValueKey<String>('level-asset:$key:${uri.toString()}'),
          width: width,
          height: height,
          fit: fit,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => fallback,
        );
      },
    );
  }
}
