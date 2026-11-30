import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_theme.dart';
import '../../data/models/github_profile.dart';

Future<void> openDeveloperPage() => launchUrl(
      Uri.parse('https://github.com/${developerProfile.username}'),
      mode: LaunchMode.externalApplication,
    );

class DeveloperFooter extends StatelessWidget {
  const DeveloperFooter({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return InkWell(
      onTap: openDeveloperPage,
      borderRadius: BorderRadius.circular(AppRadius.sm),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.xs,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: theme.dividerTheme.color ?? AppColors.surface3,
                ),
              ),
              child: const DeveloperAvatar(size: 22),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              developerProfile.displayName,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Round avatar; a person icon while offline or loading.
class DeveloperAvatar extends StatelessWidget {
  const DeveloperAvatar({super.key, required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    final fallback = Icon(Icons.person, size: size * 0.8);
    return ClipOval(
      child: Image.network(
        developerProfile.avatarUrl,
        width: size,
        height: size,
        cacheWidth: (size * 3).round(),
        fit: BoxFit.cover,
        loadingBuilder: (_, child, progress) => progress == null ? child : fallback,
        errorBuilder: (_, __, ___) => fallback,
      ),
    );
  }
}
