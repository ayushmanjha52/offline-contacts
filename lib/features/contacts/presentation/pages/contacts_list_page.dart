import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_router.dart';
import '../../domain/entities/contact.dart';
import '../cubit/contacts_list_cubit.dart';
import '../widgets/contact_tile.dart';
import '../widgets/state_views.dart';

class ContactsListPage extends StatefulWidget {
  const ContactsListPage({super.key});

  @override
  State<ContactsListPage> createState() => _ContactsListPageState();
}

class _ContactsListPageState extends State<ContactsListPage> {
  final _scroll = ScrollController();
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    if (position.pixels >= position.maxScrollExtent - 300) {
      context.read<ContactsListCubit>().loadMore();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<bool> _confirmDelete(Contact contact) async {
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete contact?'),
        content: Text(
          '${contact.fullName} will be removed from this device and from the server.',
        ),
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
    return result ?? false;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Contacts'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(64),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: SearchBar(
              key: const Key('search'),
              controller: _search,
              hintText: 'Search by name or email',
              leading: const Icon(Icons.search),
              elevation: const WidgetStatePropertyAll<double>(0),
              onChanged: context.read<ContactsListCubit>().onQueryChanged,
              trailing: [
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _search,
                  builder: (context, value, _) => value.text.isEmpty
                      ? const SizedBox.shrink()
                      : IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close),
                          onPressed: () {
                            _search.clear();
                            context.read<ContactsListCubit>().onQueryChanged(
                              '',
                            );
                          },
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('add-contact'),
        onPressed: () => context.push(AppRoutes.newContact),
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add'),
      ),
      body: BlocConsumer<ContactsListCubit, ContactsListState>(
        listenWhen: (a, b) => b.message != null && a.message != b.message,
        listener: (context, state) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(state.message!)));
          context.read<ContactsListCubit>().messageShown();
        },
        builder: (context, state) {
          return Column(
            children: [
              if (state.isOffline) const _OfflineBanner(),
              if (state.pendingCount > 0)
                _SyncBanner(
                  count: state.pendingCount,
                  offline: state.isOffline,
                  onRetry: context.read<ContactsListCubit>().retrySync,
                ),
              Expanded(child: _body(context, state)),
            ],
          );
        },
      ),
    );
  }

  Widget _body(BuildContext context, ContactsListState state) {
    final cubit = context.read<ContactsListCubit>();
    switch (state.status) {
      case ListStatus.initial:
      case ListStatus.loading:
        return const Center(child: CircularProgressIndicator());
      case ListStatus.error:
        return RefreshIndicator(
          onRefresh: cubit.refresh,
          child: StateView(
            icon: Icons.error_outline,
            title: 'Something went wrong',
            message: state.errorMessage ?? 'Could not load contacts.',
            actionLabel: 'Retry',
            onAction: cubit.loadInitial,
          ),
        );
      case ListStatus.empty:
        return RefreshIndicator(
          onRefresh: cubit.refresh,
          child: state.query.isNotEmpty
              ? StateView(
                  icon: Icons.search_off,
                  title: 'No matches',
                  message: state.isOffline
                      ? 'Nothing on this device matches "${state.query}". Results from the server will appear when you are back online.'
                      : 'No contacts match "${state.query}".',
                )
              : state.isOffline
              ? const StateView(
                  icon: Icons.wifi_off,
                  title: 'You are offline',
                  message:
                      'Contacts will download when you connect. You can still add contacts now; they sync automatically.',
                )
              : StateView(
                  icon: Icons.people_outline,
                  title: 'No contacts yet',
                  message: 'Tap Add to create your first contact.',
                  actionLabel: 'Reload',
                  onAction: cubit.loadInitial,
                ),
        );
      case ListStatus.loaded:
        final showFooter = state.hasMore || state.loadMoreError != null;
        return RefreshIndicator(
          onRefresh: cubit.refresh,
          child: ListView.builder(
            key: const Key('contacts-list'),
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: state.contacts.length + (showFooter ? 1 : 0),
            itemBuilder: (context, index) {
              if (index >= state.contacts.length) {
                return _ListFooter(
                  error: state.loadMoreError,
                  loading: state.isLoadingMore,
                  onRetry: cubit.loadMore,
                );
              }
              final contact = state.contacts[index];
              return Dismissible(
                key: ValueKey('contact-${contact.id}'),
                direction: DismissDirection.endToStart,
                background: Container(
                  alignment: Alignment.centerRight,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  color: Theme.of(context).colorScheme.errorContainer,
                  child: Icon(
                    Icons.delete_outline,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                ),
                confirmDismiss: (_) => _confirmDelete(contact),
                onDismissed: (_) => cubit.delete(contact),
                child: ContactTile(
                  contact: contact,
                  onTap: () => context.push(AppRoutes.detail(contact.id)),
                ),
              );
            },
          ),
        );
    }
  }
}

class _ListFooter extends StatelessWidget {
  const _ListFooter({
    required this.error,
    required this.loading,
    required this.onRetry,
  });

  final String? error;
  final bool loading;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    if (error != null && !loading) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Center(
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(error!),
          ),
        ),
      );
    }
    return const Padding(
      padding: EdgeInsets.all(24),
      child: Center(child: CircularProgressIndicator()),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.wifi_off, size: 18, color: scheme.onSecondaryContainer),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Offline: showing saved contacts. Changes will sync later.',
                style: TextStyle(color: scheme.onSecondaryContainer),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SyncBanner extends StatelessWidget {
  const _SyncBanner({
    required this.count,
    required this.offline,
    required this.onRetry,
  });

  final int count;
  final bool offline;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final noun = count == 1 ? 'change' : 'changes';
    return Material(
      color: scheme.tertiaryContainer,
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 8),
        child: Row(
          children: [
            Icon(
              Icons.cloud_upload_outlined,
              size: 18,
              color: scheme.onTertiaryContainer,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '$count $noun waiting to sync',
                style: TextStyle(color: scheme.onTertiaryContainer),
              ),
            ),
            if (!offline)
              TextButton(onPressed: onRetry, child: const Text('Sync now')),
            if (offline) const SizedBox(height: 40),
          ],
        ),
      ),
    );
  }
}
