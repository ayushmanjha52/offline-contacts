import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../../domain/entities/contact.dart';
import '../../domain/entities/pending_operation.dart';
import '../models/contact_model.dart';

/// The local database: contacts plus the pending-sync queue.
abstract interface class ContactsLocalDataSource {
  /// Visible contacts (not soft-deleted) ordered by name, filtered by
  /// [query] against name and email.
  Future<List<Contact>> queryContacts({
    required int limit,
    required int offset,
    String query = '',
  });

  /// Returns the contact, or null. Soft-deleted rows are only returned when
  /// [includeDeleted] is true (the sync engine needs them to send deletes).
  Future<Contact?> getContact(String id, {bool includeDeleted = false});

  /// Updates only the sync columns of a row (keeps its soft-delete flag).
  Future<void> markSyncState(String id, SyncStatus status, {String? error});

  /// Writes contacts that came from the server. Rows the user has edited on
  /// this device (pending, failed, soft-deleted, or edited and synced) are
  /// left alone: local edits win over the server copy. See the README for
  /// why (DummyJSON never stores writes, so its copy is always stale).
  Future<void> upsertFromRemote(List<Contact> contacts);

  /// Inserts or replaces a contact written by the user or the sync engine,
  /// and marks it as edited on this device.
  Future<void> saveContact(Contact contact);

  /// Hides a contact from every query while its delete waits to sync.
  Future<void> softDelete(String id);

  /// Removes the row for good.
  Future<void> hardDelete(String id);

  Future<int> countPending();

  // Sync queue
  Future<PendingOperation?> operationFor(String contactId);
  Future<int> enqueue(PendingOperation op);
  Future<void> updateOperation(PendingOperation op);
  Future<void> removeOperation(int id);

  /// All queued operations, oldest first.
  Future<List<PendingOperation>> pendingOperations();
}

class SqfliteContactsLocalDataSource implements ContactsLocalDataSource {
  SqfliteContactsLocalDataSource(this._db);
  final Database _db;

  static Future<SqfliteContactsLocalDataSource> open({
    String name = 'contacts.db',
  }) async {
    final dir = await getDatabasesPath();
    final db = await openDatabase(
      p.join(dir, name),
      version: 1,
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE contacts (
            id TEXT PRIMARY KEY,
            remote_id INTEGER,
            first_name TEXT NOT NULL,
            last_name TEXT NOT NULL,
            email TEXT NOT NULL,
            phone TEXT NOT NULL,
            image TEXT NOT NULL DEFAULT '',
            city TEXT NOT NULL DEFAULT '',
            company TEXT NOT NULL DEFAULT '',
            sync_status TEXT NOT NULL,
            last_error TEXT,
            is_deleted INTEGER NOT NULL DEFAULT 0,
            edited_locally INTEGER NOT NULL DEFAULT 0,
            updated_at INTEGER NOT NULL,
            search_text TEXT NOT NULL
          )''');
        await db.execute(
          'CREATE INDEX idx_contacts_name ON contacts(first_name, last_name)',
        );
        await db.execute('''
          CREATE TABLE sync_queue (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            contact_id TEXT NOT NULL UNIQUE,
            type TEXT NOT NULL,
            attempts INTEGER NOT NULL DEFAULT 0,
            created_at INTEGER NOT NULL,
            next_attempt_at INTEGER,
            last_error TEXT
          )''');
      },
    );
    return SqfliteContactsLocalDataSource(db);
  }

  @override
  Future<List<Contact>> queryContacts({
    required int limit,
    required int offset,
    String query = '',
  }) async {
    final q = query.trim().toLowerCase();
    final rows = await _db.query(
      'contacts',
      where: q.isEmpty
          ? 'is_deleted = 0'
          : "is_deleted = 0 AND search_text LIKE ? ESCAPE '\\'",
      whereArgs: q.isEmpty ? null : ['%${_escapeLike(q)}%'],
      // Same order as the API (by id), with contacts created on the device
      // (no remote id yet) on top. Matching the server's order keeps
      // infinite-scroll pages stable while remote pages are merged in.
      orderBy:
          'CASE WHEN remote_id IS NULL THEN 0 ELSE 1 END, remote_id, updated_at DESC',
      limit: limit,
      offset: offset,
    );
    return rows.map(ContactModel.fromRow).toList();
  }

  static String _escapeLike(String s) =>
      s.replaceAll(r'\', r'\\').replaceAll('%', r'\%').replaceAll('_', r'\_');

  @override
  Future<Contact?> getContact(String id, {bool includeDeleted = false}) async {
    final rows = await _db.query(
      'contacts',
      where: includeDeleted ? 'id = ?' : 'id = ? AND is_deleted = 0',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : ContactModel.fromRow(rows.first);
  }

  @override
  Future<void> markSyncState(String id, SyncStatus status, {String? error}) =>
      _db.update(
        'contacts',
        {'sync_status': status.name, 'last_error': error},
        where: 'id = ?',
        whereArgs: [id],
      );

  @override
  Future<void> upsertFromRemote(List<Contact> contacts) async {
    if (contacts.isEmpty) return;
    await _db.transaction((txn) async {
      for (final c in contacts) {
        final existing = await txn.query(
          'contacts',
          columns: ['sync_status', 'is_deleted', 'edited_locally'],
          where: 'id = ?',
          whereArgs: [c.id],
          limit: 1,
        );
        if (existing.isNotEmpty) {
          final row = existing.first;
          final dirty =
              row['sync_status'] != SyncStatus.synced.name ||
              row['is_deleted'] == 1 ||
              row['edited_locally'] == 1;
          if (dirty) continue;
        }
        await txn.insert(
          'contacts',
          ContactModel.toRow(c),
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
    });
  }

  @override
  Future<void> saveContact(Contact contact) => _db.insert(
    'contacts',
    ContactModel.toRow(contact, editedLocally: true),
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  @override
  Future<void> softDelete(String id) => _db.update(
    'contacts',
    {'is_deleted': 1, 'sync_status': SyncStatus.pending.name},
    where: 'id = ?',
    whereArgs: [id],
  );

  @override
  Future<void> hardDelete(String id) =>
      _db.delete('contacts', where: 'id = ?', whereArgs: [id]);

  @override
  Future<int> countPending() async {
    final result = await _db.rawQuery('SELECT COUNT(*) AS n FROM sync_queue');
    return (result.first['n'] as int?) ?? 0;
  }

  @override
  Future<PendingOperation?> operationFor(String contactId) async {
    final rows = await _db.query(
      'sync_queue',
      where: 'contact_id = ?',
      whereArgs: [contactId],
      limit: 1,
    );
    return rows.isEmpty ? null : _opFromRow(rows.first);
  }

  @override
  Future<int> enqueue(PendingOperation op) => _db.insert(
    'sync_queue',
    _opToRow(op),
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  @override
  Future<void> updateOperation(PendingOperation op) => _db.update(
    'sync_queue',
    _opToRow(op),
    where: 'id = ?',
    whereArgs: [op.id],
  );

  @override
  Future<void> removeOperation(int id) =>
      _db.delete('sync_queue', where: 'id = ?', whereArgs: [id]);

  @override
  Future<List<PendingOperation>> pendingOperations() async {
    final rows = await _db.query('sync_queue', orderBy: 'id ASC');
    return rows.map(_opFromRow).toList();
  }

  static Map<String, Object?> _opToRow(PendingOperation op) => {
    if (op.id != null) 'id': op.id,
    'contact_id': op.contactId,
    'type': op.type.name,
    'attempts': op.attempts,
    'created_at': op.createdAt.millisecondsSinceEpoch,
    'next_attempt_at': op.nextAttemptAt?.millisecondsSinceEpoch,
    'last_error': op.lastError,
  };

  static PendingOperation _opFromRow(Map<String, Object?> row) {
    final next = row['next_attempt_at'] as int?;
    return PendingOperation(
      id: row['id'] as int?,
      contactId: row['contact_id']! as String,
      type: OperationType.fromName(row['type']! as String),
      attempts: (row['attempts'] as int?) ?? 0,
      createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at']! as int),
      nextAttemptAt: next == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(next),
      lastError: row['last_error'] as String?,
    );
  }
}
