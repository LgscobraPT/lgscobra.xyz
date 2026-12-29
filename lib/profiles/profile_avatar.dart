import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../utils/initials_palette.dart';
import '../utils/media_image_helper.dart';
import '../widgets/app_icon.dart';
import 'builtin_avatar.dart';
import 'profile.dart';

class ProfileAvatar extends StatelessWidget {
  final Profile? profile;
  final double size;
  final bool showLockBadge;

  /// The derived picture for this profile (see [resolveProfileAvatarUrls]).
  ///
  /// Falls back to [Profile.avatarThumbUrl] when null.
  final String? avatarUrl;

  /// The size to decode the picture at, where the same picture is about to be
  /// shown larger and has to be there at once.
  final double? decodeSize;

  const ProfileAvatar({
    super.key,
    required this.profile,
    this.size = 40,
    this.showLockBadge = true,
    this.avatarUrl,
    this.decodeSize,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final p = profile;
    final lockBadgeSize = size * 0.34;
    final memCacheSize = ((decodeSize ?? size) * MediaQuery.devicePixelRatioOf(context)).round();

    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipOval(
            child: SizedBox(width: size, height: size, child: _buildContent(theme, p, memCacheSize)),
          ),
          if (showLockBadge && p != null && p.isPinProtected)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                width: lockBadgeSize,
                height: lockBadgeSize,
                alignment: .center,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surface,
                  shape: BoxShape.circle,
                  border: Border.all(color: theme.colorScheme.surface, width: 1),
                ),
                child: AppIcon(
                  Symbols.lock_rounded,
                  fill: 1,
                  size: lockBadgeSize * 0.7,
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildContent(ThemeData theme, Profile? p, int memCacheSize) {
    if (p == null) {
      return Container(color: theme.colorScheme.surfaceContainerHighest);
    }
    // An empty override means "nothing derived", not "suppress the profile's
    // own picture" — same absent-or-blank rule the thumb itself uses below.
    final override = avatarUrl;
    final thumb = override != null && override.isNotEmpty ? override : p.avatarThumbUrl;
    if (thumb != null && thumb.isNotEmpty) {
      final builtin = BuiltinAvatar.parse(thumb);
      if (builtin != null) return BuiltinAvatarImage(avatar: builtin, size: size);
      return Image(
        image:
            ownPhoto(thumb) ??
            MediaImageHelper.serverArtworkProvider(imageUrl: thumb, memWidth: memCacheSize, memHeight: memCacheSize),
        fit: BoxFit.cover,
        // Portraits and posters keep the face, which sits in the upper part.
        alignment: const Alignment(0, -0.7),
        errorBuilder: (context, error, stackTrace) => _initialFallback(theme, p),
        frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
          if (wasSynchronouslyLoaded || frame != null) return child;
          return _initialFallback(theme, p);
        },
      );
    }
    return _initialFallback(theme, p);
  }

  static const _photoScheme = 'data:image/png;base64,';
  static final Map<String, MemoryImage> _photos = {};

  /// A picture from the device, kept whole in the profile so that it needs no
  /// place on the server.
  static String encodePhoto(Uint8List png) => '$_photoScheme${base64Encode(png)}';

  static ImageProvider? ownPhoto(String value) {
    if (!value.startsWith(_photoScheme)) return null;
    // One provider per photo: the image cache tells them apart by identity.
    if (_photos.length > 16) _photos.clear();
    return _photos[value] ??= MemoryImage(base64Decode(value.substring(_photoScheme.length)));
  }

  Widget _initialFallback(ThemeData theme, Profile p) {
    return Container(
      color: colorForName(p.displayName, theme),
      alignment: .center,
      child: Text(
        initialOf(p.displayName),
        style: TextStyle(color: Colors.white, fontSize: size * 0.42, fontWeight: .w600, height: 1.0),
      ),
    );
  }
}
