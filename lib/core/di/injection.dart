import 'package:get_it/get_it.dart';

import '../../features/contacts/data/datasources/contacts_local_data_source.dart';
import '../../features/contacts/data/datasources/contacts_remote_data_source.dart';
import '../../features/contacts/data/repositories/contacts_repository_impl.dart';
import '../../features/contacts/data/sync/sync_engine.dart';
import '../../features/contacts/domain/repositories/contacts_repository.dart';
import '../../features/contacts/domain/usecases/contact_usecases.dart';
import '../network/connectivity_service.dart';
import '../network/dio_client.dart';
import '../utils/async_lock.dart';

final GetIt getIt = GetIt.instance;

/// Registers every dependency. Widgets never reach for these directly: the
/// router builds each screen's cubit from here and hands it down through
/// BlocProvider.
Future<void> configureDependencies() async {
  final local = await SqfliteContactsLocalDataSource.open();
  final lock = AsyncLock();
  final connectivity = ConnectivityPlusService();
  final remote = DioContactsRemoteDataSource(buildDio());

  getIt
    ..registerSingleton<ConnectivityService>(connectivity)
    ..registerSingleton<ContactsLocalDataSource>(local)
    ..registerSingleton<ContactsRemoteDataSource>(remote)
    ..registerSingleton<SyncEngine>(
      SyncEngine(
        local: local,
        remote: remote,
        connectivity: connectivity,
        lock: lock,
      ),
    )
    ..registerSingleton<ContactsRepository>(
      ContactsRepositoryImpl(
        local: local,
        remote: remote,
        connectivity: connectivity,
        sync: getIt<SyncEngine>(),
        lock: lock,
      ),
    )
    ..registerFactory(() => GetContactsPage(getIt<ContactsRepository>()))
    ..registerFactory(() => GetContact(getIt<ContactsRepository>()))
    ..registerFactory(() => SaveContact(getIt<ContactsRepository>()))
    ..registerFactory(() => DeleteContact(getIt<ContactsRepository>()));

  getIt<SyncEngine>().start();
}
