import 'package:dio/dio.dart';

import '../../../../core/network/api_exception.dart';
import '../../domain/entities/contact.dart';
import '../models/contact_model.dart';

class RemotePage {
  const RemotePage({required this.contacts, required this.total});
  final List<Contact> contacts;
  final int total;
}

abstract interface class ContactsRemoteDataSource {
  /// GET /users (or /users/search when [query] is not empty).
  Future<RemotePage> fetchPage({
    required int limit,
    required int skip,
    String query = '',
    CancelToken? cancelToken,
  });

  /// POST /users/add. Returns the id the server assigned.
  Future<int> create(Contact contact);

  /// PUT /users/{remoteId}.
  Future<void> update(int remoteId, Contact contact);

  /// DELETE /users/{remoteId}.
  Future<void> delete(int remoteId);
}

class DioContactsRemoteDataSource implements ContactsRemoteDataSource {
  DioContactsRemoteDataSource(this._dio);
  final Dio _dio;

  static const _fields =
      'id,firstName,lastName,email,phone,image,address,company';

  @override
  Future<RemotePage> fetchPage({
    required int limit,
    required int skip,
    String query = '',
    CancelToken? cancelToken,
  }) async {
    final path = query.isEmpty ? '/users' : '/users/search';
    final params = <String, dynamic>{
      'limit': limit,
      'skip': skip,
      'select': _fields,
      if (query.isNotEmpty) 'q': query,
    };
    final data = await _guard(
      () => _dio.get<Map<String, dynamic>>(
        path,
        queryParameters: params,
        cancelToken: cancelToken,
      ),
    );
    final users = (data['users'] as List<dynamic>? ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(ContactModel.fromApi)
        .toList();
    final total = (data['total'] as num?)?.toInt() ?? users.length;
    return RemotePage(contacts: users, total: total);
  }

  @override
  Future<int> create(Contact contact) async {
    final data = await _guard(
      () => _dio.post<Map<String, dynamic>>(
        '/users/add',
        data: ContactModel.toApi(contact),
      ),
    );
    return (data['id'] as num).toInt();
  }

  @override
  Future<void> update(int remoteId, Contact contact) async {
    await _guard(
      () => _dio.put<Map<String, dynamic>>(
        '/users/$remoteId',
        data: ContactModel.toApi(contact),
      ),
    );
  }

  @override
  Future<void> delete(int remoteId) async {
    await _guard(() => _dio.delete<Map<String, dynamic>>('/users/$remoteId'));
  }

  Future<Map<String, dynamic>> _guard(
    Future<Response<Map<String, dynamic>>> Function() request,
  ) async {
    try {
      final response = await request();
      return response.data ?? const <String, dynamic>{};
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }
}
