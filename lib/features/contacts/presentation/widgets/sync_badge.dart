import 'package:flutter/material.dart';

import '../../domain/entities/contact.dart';

/// Small icon showing whether a contact's latest change reached the server.
class SyncBadge extends StatelessWidget {
  const SyncBadge({super.key, required this.status, this.showLabel = false});

  final SyncStatus status;
  final bool showLabel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final (IconData icon, Color color, String label) = switch (status) {
      SyncStatus.synced => (
        Icons.cloud_done_outlined,
        scheme.primary,
        'Synced',
      ),
      SyncStatus.pending => (
        Icons.cloud_upload_outlined,
        scheme.tertiary,
        'Waiting to sync',
      ),
      SyncStatus.failed => (
        Icons.cloud_off_outlined,
        scheme.error,
        'Sync failed',
      ),
    };
    final iconWidget = Icon(icon, size: 18, color: color, semanticLabel: label);
    if (!showLabel) {
      return Tooltip(message: label, child: iconWidget);
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        iconWidget,
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            label,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(
              context,
            ).textTheme.labelLarge?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}
