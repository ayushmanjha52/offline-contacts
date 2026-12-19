import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/connectivity_service.dart';
import '../../domain/entities/contact.dart';
import '../../domain/repositories/contacts_repository.dart';
import '../../domain/usecases/contact_usecases.dart';

enum ListStatus { initial, loading, loaded, empty, error }

class ContactsListState extends Equatable {
  const ContactsListState({
    this.status = ListStatus.initial,
    this.contacts = const [],
    this.query = '',
    this.hasMore = true,
    this.isLoadingMore = false,
    this.isOffline = false,
    this.fromCache = false,
    this.pendingCount = 0,
    this.errorMessage,
    this.loadMoreError,
    this.message,
  });

  final ListStatus status;
  final List<Contact> contacts;
  final String query;
  final bool hasMore;
  final bool isLoadingMore;
  final bool isOffline;

  /// The last load could not reach the server and shows cached data.
  final bool fromCache;
  final int pendingCount;
  final String? errorMessage;
  final String? loadMoreError;

  /// One-off message for a snackbar (e.g. a failed delete).
  final String? message;

  ContactsListState copyWith({
    ListStatus? status,
    List<Contact>? contacts,
    String? query,
    bool? hasMore,
    bool? isLoadingMore,
    bool? isOffline,
    bool? fromCache,
    int? pendingCount,
    String? errorMessage,
    bool clearError = false,
    String? loadMoreError,
    bool clearLoadMoreError = false,
    String? message,
    bool clearMessage = false,
  }) {
    return ContactsListState(
      status: status ?? this.status,
      contacts: contacts ?? this.contacts,
      query: query ?? this.query,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isOffline: isOffline ?? this.isOffline,
      fromCache: fromCache ?? this.fromCache,
      pendingCount: pendingCount ?? this.pendingCount,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      loadMoreError: clearLoadMoreError
          ? null
          : (loadMoreError ?? this.loadMoreError),
      message: clearMessage ? null : (message ?? this.message),
    );
  }

  @override
  List<Object?> get props => [
    status,
    contacts,
    query,
    hasMore,
    isLoadingMore,
    isOffline,
    fromCache,
    pendingCount,
    errorMessage,
    loadMoreError,
    message,
  ];
}

class ContactsListCubit extends Cubit<ContactsListState> {
  ContactsListCubit({
    required GetContactsPage getPage,
    required DeleteContact deleteContact,
    required ContactsRepository repository,
    required ConnectivityService connectivity,
    this.searchDebounce = const Duration(milliseconds: 350),
  }) : _getPage = getPage,
       _deleteContact = deleteContact,
       _repository = repository,
       _connectivity = connectivity,
       super(const ContactsListState());

  final GetContactsPage _getPage;
  final DeleteContact _deleteContact;
  final ContactsRepository _repository;
  final ConnectivityService _connectivity;
  final Duration searchDebounce;

  StreamSubscription<void>? _changesSub;
  StreamSubscription<bool>? _connectivitySub;
  Timer? _debounce;

  /// Bumped on every new query or refresh. A response whose id is no longer
  /// current is stale (e.g. an older search that finished late) and dropped.
  int _requestId = 0;
  int _pagesLoaded = 0;
  final Set<String> _deleting = {};

  Future<void> start() async {
    _changesSub = _repository.changes.listen((_) => _reloadFromLocal());
    _connectivitySub = _connectivity.onStatusChange.listen(_onConnectivity);
    final online = await _connectivity.isOnline();
    if (isClosed) return;
    emit(state.copyWith(isOffline: !online));
    await loadInitial();
  }

  Future<void> loadInitial() => _loadFirstPage(state.query, showSpinner: true);

  /// Pull-to-refresh: re-syncs page one, keeping the list on screen.
  Future<void> refresh() => _loadFirstPage(state.query, showSpinner: false);

  /// Called on every keystroke; the search runs after [searchDebounce].
  void onQueryChanged(String value) {
    _debounce?.cancel();
    final query = value.trim();
    _debounce = Timer(searchDebounce, () {
      if (query == state.query) return;
      _loadFirstPage(query, showSpinner: true);
    });
  }

  Future<void> _loadFirstPage(String query, {required bool showSpinner}) async {
    final requestId = ++_requestId;
    emit(
      state.copyWith(
        query: query,
        status: showSpinner || state.contacts.isEmpty
            ? ListStatus.loading
            : state.status,
        contacts: showSpinner ? const [] : state.contacts,
        isLoadingMore: false,
        clearError: true,
        clearLoadMoreError: true,
      ),
    );
    try {
      final page = await _getPage(page: 0, query: query);
      if (requestId != _requestId || isClosed) return;
      _pagesLoaded = 1;
      final visible = _withoutDeleting(page.contacts);
      final pending = await _repository.pendingCount();
      if (requestId != _requestId || isClosed) return;

      if (visible.isEmpty && page.remoteError != null) {
        // Nothing cached and the network failed: show an error with retry.
        emit(
          state.copyWith(
            status: ListStatus.error,
            contacts: const [],
            errorMessage: page.remoteError,
            hasMore: false,
            fromCache: true,
            pendingCount: pending,
          ),
        );
        return;
      }
      emit(
        state.copyWith(
          status: visible.isEmpty ? ListStatus.empty : ListStatus.loaded,
          contacts: visible,
          hasMore: page.hasMore,
          fromCache: page.fromCacheOnly,
          pendingCount: pending,
        ),
      );
    } catch (e) {
      if (requestId != _requestId || isClosed) return;
      emit(
        state.copyWith(
          status: state.contacts.isEmpty ? ListStatus.error : state.status,
          errorMessage: 'Could not load contacts: $e',
        ),
      );
    }
  }

  Future<void> loadMore() async {
    if (!state.hasMore ||
        state.isLoadingMore ||
        state.status != ListStatus.loaded) {
      return;
    }
    final requestId = _requestId;
    emit(state.copyWith(isLoadingMore: true, clearLoadMoreError: true));
    try {
      final page = await _getPage(page: _pagesLoaded, query: state.query);
      if (requestId != _requestId || isClosed) return;
      _pagesLoaded++;
      final seen = state.contacts.map((c) => c.id).toSet();
      final merged = [
        ...state.contacts,
        ..._withoutDeleting(page.contacts).where((c) => !seen.contains(c.id)),
      ];
      emit(
        state.copyWith(
          contacts: merged,
          hasMore: page.hasMore,
          isLoadingMore: false,
          fromCache: page.fromCacheOnly,
        ),
      );
    } catch (e) {
      if (requestId != _requestId || isClosed) return;
      emit(
        state.copyWith(
          isLoadingMore: false,
          loadMoreError: 'Could not load more. Tap to retry.',
        ),
      );
    }
  }

  /// Optimistic delete: the row disappears now; the repository queues the
  /// server call. If the local write itself fails the row comes back.
  Future<void> delete(Contact contact) async {
    final before = state.contacts;
    _deleting.add(contact.id);
    final after = before.where((c) => c.id != contact.id).toList();
    emit(
      state.copyWith(
        contacts: after,
        status: after.isEmpty ? ListStatus.empty : ListStatus.loaded,
      ),
    );
    try {
      await _deleteContact(contact.id);
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          contacts: before,
          status: ListStatus.loaded,
          message: 'Could not delete ${contact.fullName}',
        ),
      );
    } finally {
      _deleting.remove(contact.id);
    }
  }

  Future<void> retrySync() => _repository.retrySync();

  void messageShown() => emit(state.copyWith(clearMessage: true));

  List<Contact> _withoutDeleting(List<Contact> contacts) =>
      contacts.where((c) => !_deleting.contains(c.id)).toList();

  Future<void> _reloadFromLocal() async {
    if (state.status == ListStatus.loading ||
        state.status == ListStatus.initial) {
      return;
    }
    final requestId = _requestId;
    final pages = _pagesLoaded < 1 ? 1 : _pagesLoaded;
    final contacts = await _repository.readLocal(
      limit: pages * ContactsRepository.pageSize,
      query: state.query,
    );
    final pending = await _repository.pendingCount();
    if (requestId != _requestId || isClosed) return;
    final visible = _withoutDeleting(contacts);
    if (visible.isEmpty && state.status == ListStatus.error) return;
    emit(
      state.copyWith(
        contacts: visible,
        pendingCount: pending,
        status: visible.isEmpty ? ListStatus.empty : ListStatus.loaded,
      ),
    );
  }

  void _onConnectivity(bool online) {
    if (isClosed) return;
    final wasOffline = state.isOffline;
    emit(state.copyWith(isOffline: !online));
    // Back online with nothing useful on screen: try the network again.
    if (online &&
        wasOffline &&
        (state.status == ListStatus.error ||
            state.status == ListStatus.empty ||
            state.fromCache)) {
      unawaited(refresh());
    }
  }

  @override
  Future<void> close() async {
    _debounce?.cancel();
    await _changesSub?.cancel();
    await _connectivitySub?.cancel();
    return super.close();
  }
}
