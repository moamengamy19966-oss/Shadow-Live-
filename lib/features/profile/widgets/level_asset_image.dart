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

  final String assetKey;
  final Widget fallback;
  final double? width;
  final double? height;
  final BoxFit fit;
  final LevelAssetUriResolver? resolveUri;

  Widget _buildNetworkImage(Uri uri, String key) {
    final resolved = uri.hasScheme
        ? uri
        : Uri.parse(
            ShadowAssetRegistry.apiBase.trim().isEmpty
                ? ShadowAssetRegistry.fallbackApiBase
                : ShadowAssetRegistry.apiBase.trim(),
          ).resolveUri(uri);
    return Image.network(
      resolved.toString(),
      key: ValueKey<String>('level-asset:$key:${resolved.toString()}'),
      width: width,
      height: height,
      fit: fit,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      errorBuilder: (_, __, ___) => fallback,
    );
  }

  @override
  Widget build(BuildContext context) {
    final key = assetKey.trim();
    if (key.isEmpty) return fallback;

    final syncUri =
        resolveUri == null ? ShadowAssetRegistry.cachedSync(key) : null;
    if (syncUri != null) {
      return _buildNetworkImage(syncUri, key);
    }

    final future = (resolveUri ?? ShadowAssetRegistry.remoteUrl)(key);
    return FutureBuilder<Uri?>(
      future: future,
      builder: (context, snapshot) {
        final uri = snapshot.data;
        if (uri == null) return fallback;
        return _buildNetworkImage(uri, key);
      },
    );
  }
}
