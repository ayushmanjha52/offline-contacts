import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../domain/entities/contact.dart';
import '../cubit/contact_detail_cubit.dart';
import '../widgets/contact_avatar.dart';
import '../widgets/state_views.dart';
import '../widgets/sync_badge.dart';

class ContactDetailPage extends StatelessWidget {
  const ContactDetailPage({super.key});

  Future<void> _delete(BuildContext context, Contact contact) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete contact?'),
        content: Text('${contact.fullName} will be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    // The local write is instant; the server call is queued.
    await context.read<ContactDetailCubit>().delete();
    if (!context.mounted) return;
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(AppRoutes.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ContactDetailCubit, ContactDetailState>(
      builder: (context, state) {
        final contact = state.contact;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Contact'),
            actions: [
              if (state.status == DetailStatus.loaded && contact != null) ...[
                IconButton(
                  tooltip: 'Edit',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => context.push(AppRoutes.edit(contact.id)),
                ),
                IconButton(
                  tooltip: 'Delete',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(context, contact),
                ),
              ],
            ],
          ),
          body: switch (state.status) {
            DetailStatus.loading => const Center(
              child: CircularProgressIndicator(),
            ),
            DetailStatus.notFound || DetailStatus.deleted => const StateView(
              icon: Icons.person_off_outlined,
              title: 'Contact not found',
              message: 'It may have been deleted.',
            ),
            DetailStatus.loaded => _Details(contact: contact!),
          },
        );
      },
    );
  }
}

class _Details extends StatelessWidget {
  const _Details({required this.contact});
  final Contact contact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Center(child: ContactAvatar(contact: contact, radius: 48)),
        const SizedBox(height: 16),
        Text(
          contact.fullName,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall,
        ),
        const SizedBox(height: 8),
        Center(child: SyncBadge(status: contact.syncStatus, showLabel: true)),
        if (contact.syncStatus != SyncStatus.synced &&
            contact.lastError != null) ...[
          const SizedBox(height: 4),
          Text(
            contact.lastError!,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        const SizedBox(height: 24),
        _Field(
          icon: Icons.email_outlined,
          label: 'Email',
          value: contact.email,
        ),
        _Field(
          icon: Icons.phone_outlined,
          label: 'Phone',
          value: contact.phone,
        ),
        _Field(
          icon: Icons.location_city_outlined,
          label: 'City',
          value: contact.city,
        ),
        _Field(
          icon: Icons.business_outlined,
          label: 'Company',
          value: contact.company,
        ),
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field({required this.icon, required this.label, required this.value});

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon),
      title: Text(label),
      subtitle: SelectableText(value.trim().isEmpty ? 'Not provided' : value),
    );
  }
}
