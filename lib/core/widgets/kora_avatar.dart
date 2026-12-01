import 'package:material_ui/material_ui.dart';

/// User or group avatar with network image support, initials fallback, and online dot.
class KoraAvatar extends StatelessWidget {
  const KoraAvatar({
    super.key,
    required this.displayName,
    this.avatarUrl,
    this.radius = 22,
    this.isOnline = false,
  });

  final String displayName;
  final String? avatarUrl;
  final double radius;
  final bool isOnline;

  String get _initials {
    final parts = displayName.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty || parts.first.isEmpty) return '?';
    if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
    return (parts.first[0] + parts.last[0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final hasImage = avatarUrl != null && avatarUrl!.trim().isNotEmpty;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        CircleAvatar(
          radius: radius,
          backgroundColor: colorScheme.primaryContainer,
          foregroundColor: colorScheme.onPrimaryContainer,
          backgroundImage: hasImage ? NetworkImage(avatarUrl!) : null,
          onBackgroundImageError: hasImage ? (_, _) {} : null,
          child: hasImage
              ? null
              : Text(
                  _initials,
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: radius * 0.72,
                  ),
                ),
        ),
        if (isOnline)
          Positioned(
            right: 0,
            bottom: 0,
            child: Container(
              width: radius * 0.52,
              height: radius * 0.52,
              decoration: BoxDecoration(
                color: const Color(0xFF16A34A),
                shape: BoxShape.circle,
                border: Border.all(
                  color: colorScheme.surface,
                  width: 2,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
