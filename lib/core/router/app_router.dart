import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../features/contacts/domain/repositories/contacts_repository.dart';
import '../../features/contacts/domain/usecases/contact_usecases.dart';
import '../../features/contacts/presentation/cubit/contact_detail_cubit.dart';
import '../../features/contacts/presentation/cubit/contact_form_cubit.dart';
import '../../features/contacts/presentation/cubit/contacts_list_cubit.dart';
import '../../features/contacts/presentation/pages/contact_detail_page.dart';
import '../../features/contacts/presentation/pages/contact_form_page.dart';
import '../../features/contacts/presentation/pages/contacts_list_page.dart';
import '../di/injection.dart';
import '../network/connectivity_service.dart';

class AppRoutes {
  const AppRoutes._();

  static const home = '/';
  static const newContact = '/contacts/new';
  static String detail(String id) => '/contacts/$id';
  static String edit(String id) => '/contacts/$id/edit';
}

GoRouter buildRouter() {
  return GoRouter(
    initialLocation: AppRoutes.home,
    routes: [
      GoRoute(
        path: AppRoutes.home,
        builder: (context, state) => BlocProvider(
          create: (_) => ContactsListCubit(
            getPage: getIt<GetContactsPage>(),
            deleteContact: getIt<DeleteContact>(),
            repository: getIt<ContactsRepository>(),
            connectivity: getIt<ConnectivityService>(),
          )..start(),
          child: const ContactsListPage(),
        ),
      ),
      // Declared before /contacts/:id so "new" is not read as an id.
      GoRoute(
        path: AppRoutes.newContact,
        builder: (context, state) => BlocProvider(
          create: (_) => ContactFormCubit(
            saveContact: getIt<SaveContact>(),
            getContact: getIt<GetContact>(),
          ),
          child: const ContactFormPage(),
        ),
      ),
      GoRoute(
        path: '/contacts/:id',
        builder: (context, state) {
          final id = state.pathParameters['id']!;
          return BlocProvider(
            create: (_) => ContactDetailCubit(
              contactId: id,
              getContact: getIt<GetContact>(),
              deleteContact: getIt<DeleteContact>(),
              repository: getIt<ContactsRepository>(),
            )..start(),
            child: const ContactDetailPage(),
          );
        },
        routes: [
          GoRoute(
            path: 'edit',
            builder: (context, state) {
              final id = state.pathParameters['id']!;
              return BlocProvider(
                create: (_) => ContactFormCubit(
                  saveContact: getIt<SaveContact>(),
                  getContact: getIt<GetContact>(),
                  contactId: id,
                )..load(),
                child: const ContactFormPage(),
              );
            },
          ),
        ],
      ),
    ],
  );
}
