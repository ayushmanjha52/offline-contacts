import 'package:flutter/material.dart';

import '../../domain/entities/contact.dart';
import 'contact_avatar.dart';
import 'sync_badge.dart';

class ContactTile extends StatelessWidget {
  const ContactTile({super.key, required this.contact, required this.onTap});

  final Contact contact;
  final VoidCallback onTap;

  static String _orDash(String v) => v.trim().isEmpty ? '—' : v;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return ListTile(
      onTap: onTap,
      isThreeLine: true,
      leading: ContactAvatar(contact: contact),
      title: Text(
        contact.fullName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textTheme.titleMedium,
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            _orDash(contact.email),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          Text(
            _orDash(contact.phone),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
      trailing: contact.syncStatus == SyncStatus.synced
          ? null
          : SyncBadge(status: contact.syncStatus),
    );
  }
}
