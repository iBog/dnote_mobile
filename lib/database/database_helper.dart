import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../models/book.dart';
import '../models/note.dart';

/// System-table keys (identical to the original Dnote client).
class SystemKeys {
  static const schema = 'schema';
  static const remoteSchema = 'remote_schema';
  static const lastSyncTime = 'last_sync_time';
  static const lastMaxUsn = 'last_max_usn';
  static const sessionToken = 'session_token';
  static const sessionTokenExpiry = 'session_token_expiry';
  static const email = 'email';
  static const apiEndpoint = 'api_endpoint';
  static const signInPromptDismissed = 'sign_in_prompt_dismissed';
  static const themeMode = 'theme_mode';
}

/// Opens and queries the local SQLite database.
///
/// The schema matches the original Dnote client (`books`, `system`, `notes`
/// plus an FTS5 full-text index) so that syncing with a Dnote server works
/// with the same semantics.
class DatabaseHelper {
  DatabaseHelper._();

  static final DatabaseHelper instance = DatabaseHelper._();

  static const _dbDirName = 'dnote';
  static const _dbFileName = 'dnote.db';

  /// 1: original schema (matches the Dnote CLI).
  /// 2: unique index on `system(key)`, so upserts cannot duplicate a key.
  /// 3: indexes on `notes`, which had none at all.
  static const _dbVersion = 3;

  Database? _db;
  bool _ftsEnabled = false;

  Future<Database> get database async => _db ??= await _open();

  /// Initializes the database factory for desktop and opens the database.
  Future<void> init() async {
    await database;
  }

  Future<Database> _open() async {
    if (!kIsWeb &&
        (Platform.isLinux || Platform.isWindows || Platform.isMacOS)) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final supportDir = await getApplicationSupportDirectory();
    final dbDir = Directory(p.join(supportDir.path, _dbDirName));
    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }

    final db = await openDatabase(
      p.join(dbDir.path, _dbFileName),
      version: _dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
    // `_onCreate` runs only when the file is first created, so the flag it
    // sets is gone by the next launch. Derive it from the actual schema on
    // every open instead.
    await _detectFts(db);
    return db;
  }

  /// Records whether the FTS5 index exists in this database file.
  Future<void> _detectFts(DatabaseExecutor db) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'note_fts'",
    );
    _ftsEnabled = rows.isNotEmpty;
  }

  Future<void> _onCreate(Database db, int version) async {
    await db.execute('''
      CREATE TABLE books (
        uuid text PRIMARY KEY,
        label text NOT NULL,
        dirty bool DEFAULT false,
        usn int DEFAULT 0 NOT NULL,
        deleted bool DEFAULT false
      )
    ''');
    await db.execute('CREATE UNIQUE INDEX idx_books_label ON books(label)');
    await db.execute('''
      CREATE TABLE system (
        key string NOT NULL,
        value text NOT NULL
      )
    ''');
    await db.execute(_systemKeyIndexSql);
    await db.execute('''
      CREATE TABLE notes (
        uuid text NOT NULL,
        book_uuid text NOT NULL,
        body text NOT NULL,
        added_on integer NOT NULL,
        edited_on integer DEFAULT 0,
        dirty bool DEFAULT false,
        usn int DEFAULT 0 NOT NULL,
        deleted bool DEFAULT false
      )
    ''');
    for (final sql in _noteIndexesSql) {
      await db.execute(sql);
    }

    // FTS5 is unavailable on some Android builds (e.g. this emulator image);
    // in that case we skip the full-text index and fall back to LIKE search.
    // Whether the table ended up being created is re-detected on every open
    // by `_detectFts`, so no flag is set here.
    try {
      await db.execute(
        'CREATE VIRTUAL TABLE note_fts USING fts5('
        'content=notes, body, '
        "tokenize=\"porter unicode61 categories 'L* N* Co Ps Pe'\""
        ')',
      );
      await db.execute('''
        CREATE TRIGGER notes_after_insert AFTER INSERT ON notes BEGIN
          INSERT INTO note_fts(rowid, body) VALUES (new.rowid, new.body);
        END
      ''');
      await db.execute('''
        CREATE TRIGGER notes_after_delete AFTER DELETE ON notes BEGIN
          INSERT INTO note_fts(note_fts, rowid, body)
          VALUES ('delete', old.rowid, old.body);
        END
      ''');
      await db.execute('''
        CREATE TRIGGER notes_after_update AFTER UPDATE ON notes BEGIN
          INSERT INTO note_fts(note_fts, rowid, body)
          VALUES ('delete', old.rowid, old.body);
          INSERT INTO note_fts(rowid, body) VALUES (new.rowid, new.body);
        END
      ''');
    } catch (_) {
      // No FTS5 in this SQLite build; search falls back to LIKE.
    }

    await db.insert('system', {'key': SystemKeys.schema, 'value': '14'});
    await db.insert('system', {'key': SystemKeys.remoteSchema, 'value': '1'});
  }

  static const _systemKeyIndexSql =
      'CREATE UNIQUE INDEX IF NOT EXISTS idx_system_key ON system(key)';

  /// Indexes for `notes`. Without them every note lookup is a full table
  /// scan, and a sync does one per note the server sends.
  ///
  /// `idx_notes_uuid` is deliberately NOT unique: an existing database could
  /// already hold a duplicate uuid, and failing the migration would be worse
  /// than the duplicate.
  ///
  /// `idx_notes_dirty` is partial because `dirty = 0` holds for nearly every
  /// row, which would make a plain index on the column useless.
  static const _noteIndexesSql = [
    'CREATE INDEX IF NOT EXISTS idx_notes_uuid ON notes(uuid)',
    'CREATE INDEX IF NOT EXISTS idx_notes_book '
        'ON notes(book_uuid, deleted, added_on)',
    'CREATE INDEX IF NOT EXISTS idx_notes_dirty '
        'ON notes(book_uuid) WHERE dirty = 1',
  ];

  /// Runs the pending schema migrations against [db]. Same code path as the
  /// `onUpgrade` callback, reachable from tests.
  @visibleForTesting
  Future<void> upgradeSchema(Database db, int oldVersion) =>
      _onUpgrade(db, oldVersion, _dbVersion);

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      // Without a unique key, the old read-then-write upsert could leave more
      // than one row per key. Keep the most recently written one, then let the
      // index enforce uniqueness from here on.
      await db.execute(
        'DELETE FROM system WHERE rowid NOT IN '
        '(SELECT max(rowid) FROM system GROUP BY key)',
      );
      await db.execute(_systemKeyIndexSql);
    }
    if (oldVersion < 3) {
      for (final sql in _noteIndexesSql) {
        await db.execute(sql);
      }
    }
  }

  bool get ftsEnabled => _ftsEnabled;

  /// Resolves an executor to use: an in-flight transaction if given,
  /// otherwise the main database.
  Future<DatabaseExecutor> _exec(DatabaseExecutor? txn) async =>
      txn ?? await database;

  // ---------------------------------------------------------------------
  // System config
  // ---------------------------------------------------------------------

  Future<String?> getSystemString(
    String key, {
    DatabaseExecutor? txn,
  }) async {
    final db = await _exec(txn);
    final rows = await db.query('system',
        columns: ['value'], where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value'] as String;
  }

  Future<int?> getSystemInt(String key, {DatabaseExecutor? txn}) async {
    final value = await getSystemString(key, txn: txn);
    return value == null ? null : int.tryParse(value);
  }

  /// Writes a system key in a single statement.
  ///
  /// The previous read-then-insert-or-update pair had an await between the two
  /// halves, so two interleaved writers could both decide to insert. `INSERT
  /// OR REPLACE` leans on the unique index instead and is atomic. (Not the
  /// `ON CONFLICT` upsert syntax: that needs SQLite 3.24, which is newer than
  /// what the oldest supported Android ships.)
  Future<void> upsertSystem(String key, String value,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.rawInsert(
      'INSERT OR REPLACE INTO system (key, value) VALUES (?, ?)',
      [key, value],
    );
  }

  Future<void> deleteSystem(String key, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.delete('system', where: 'key = ?', whereArgs: [key]);
  }

  // ---------------------------------------------------------------------
  // Books
  // ---------------------------------------------------------------------

  /// Lists active books ordered by label with their note counts.
  Future<List<Book>> getBooks() async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT books.uuid, books.label, books.usn, books.dirty, books.deleted,
             count(notes.uuid) AS note_count
      FROM books
      LEFT JOIN notes ON notes.book_uuid = books.uuid AND notes.deleted = false
      WHERE books.deleted = false
      GROUP BY books.uuid
      ORDER BY books.label ASC
    ''');
    return rows.map(Book.fromRow).toList();
  }

  Future<Book?> getBookByUUID(String uuid, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.query('books',
        where: 'uuid = ?', whereArgs: [uuid], limit: 1);
    if (rows.isEmpty) return null;
    return Book.fromRow(rows.first);
  }

  Future<String?> getBookUUIDByLabel(String label,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.query('books',
        columns: ['uuid'], where: 'label = ?', whereArgs: [label], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['uuid'] as String;
  }

  /// Returns the uuid of the book with [label], creating it (marked dirty)
  /// if it does not exist yet. Same behaviour as `dnote add`.
  Future<String> ensureBook(String label, {DatabaseExecutor? txn}) async {
    final existing = await getBookUUIDByLabel(label, txn: txn);
    if (existing != null) return existing;

    final book = Book(
      uuid: const Uuid().v4(),
      label: label,
      usn: 0,
      deleted: false,
      dirty: true,
    );
    await insertBook(book, txn: txn);
    return book.uuid;
  }

  Future<void> insertBook(Book book, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.insert('books', {
      'uuid': book.uuid,
      'label': book.label,
      'usn': book.usn,
      'dirty': book.dirty ? 1 : 0,
      'deleted': book.deleted ? 1 : 0,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<void> renameBook(String uuid, String label,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.update('books', {'label': label, 'dirty': 1},
        where: 'uuid = ?', whereArgs: [uuid]);
  }

  Future<void> expungeBook(String uuid, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.delete('books', where: 'uuid = ?', whereArgs: [uuid]);
  }

  /// Marks all non-deleted books and notes as dirty and resets last_max_usn.
  /// Used when uploading local data to an empty server.
  Future<void> prepareEmptyServerSync({DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.rawUpdate('UPDATE books SET usn = 0, dirty = 1 WHERE deleted = 0');
    await db.rawUpdate('UPDATE notes SET usn = 0, dirty = 1 WHERE deleted = 0');
    await upsertSystem(SystemKeys.lastMaxUsn, '0', txn: db);
  }

  Future<int> countActiveBooks({DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery(
        'SELECT count(*) AS c FROM books WHERE deleted = 0');
    return rows.first['c'] as int? ?? 0;
  }

  Future<int> countActiveNotes({DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery(
        'SELECT count(*) AS c FROM notes WHERE deleted = 0');
    return rows.first['c'] as int? ?? 0;
  }

  // ---------------------------------------------------------------------
  // Notes
  // ---------------------------------------------------------------------

  /// Lists active notes of a book ordered by creation time (CLI behaviour).
  Future<List<Note>> getNotes(String bookUuid) async {
    final db = await database;
    final rows = await db.rawQuery('''
      SELECT uuid, book_uuid, body, added_on, edited_on, usn, dirty, deleted
      FROM notes
      WHERE book_uuid = ? AND deleted = 0
      ORDER BY added_on ASC
    ''', [bookUuid]);
    return rows.map(Note.fromRow).toList();
  }

  /// Loads an active note by uuid, with its book label joined in so callers
  /// can show it without a second query.
  Future<Note?> getActiveNote(String uuid, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery('''
      SELECT notes.uuid, notes.book_uuid, notes.body, notes.added_on,
             notes.edited_on, notes.usn, notes.dirty, notes.deleted,
             books.label AS book_label
      FROM notes
      LEFT JOIN books ON books.uuid = notes.book_uuid
      WHERE notes.uuid = ? AND notes.deleted = 0
    ''', [uuid]);
    if (rows.isEmpty) return null;
    return Note.fromRow(rows.first);
  }

  Future<Note?> getNoteByUUID(String uuid, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery(
      'SELECT uuid, book_uuid, body, added_on, edited_on, usn, dirty, deleted '
      'FROM notes WHERE uuid = ?',
      [uuid],
    );
    if (rows.isEmpty) return null;
    return Note.fromRow(rows.first);
  }

  Future<void> insertNote(Note note, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.insert('notes', note.toRow());
  }

  /// Adds a note to [bookLabel], creating the book if needed.
  /// Returns the inserted note. Same behaviour as `dnote add`.
  Future<Note> addNote(String bookLabel, String body) async {
    final db = await database;
    final bookUuid = await ensureBook(bookLabel);
    final nowNano = DateTime.now().microsecondsSinceEpoch * 1000;
    final note = Note(
      uuid: const Uuid().v4(),
      bookUuid: bookUuid,
      body: body,
      addedOn: nowNano,
      editedOn: 0,
      usn: 0,
      deleted: false,
      dirty: true,
    );
    await db.insert('notes', note.toRow());
    return note;
  }

  Future<void> updateNoteContent(String uuid, String body,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final nowNano = DateTime.now().microsecondsSinceEpoch * 1000;
    await db.update('notes', {'body': body, 'edited_on': nowNano, 'dirty': 1},
        where: 'uuid = ?', whereArgs: [uuid]);
  }

  Future<void> moveNote(String uuid, String bookUuid,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final nowNano = DateTime.now().microsecondsSinceEpoch * 1000;
    await db.update('notes',
        {'book_uuid': bookUuid, 'edited_on': nowNano, 'dirty': 1},
        where: 'uuid = ?', whereArgs: [uuid]);
  }

  /// Soft-deletes a note (clears body, marks dirty). Same as `dnote remove`.
  Future<void> removeNoteByUuid(String uuid, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.rawUpdate(
      'UPDATE notes SET deleted = ?, dirty = ?, body = ? WHERE uuid = ?',
      [1, 1, '', uuid],
    );
  }

  /// Soft-deletes all notes in a book and the book itself.
  /// Same as `dnote remove <book>`.
  Future<void> removeBookByLabel(String label) async {
    final db = await database;
    final bookUuid = await getBookUUIDByLabel(label);
    if (bookUuid == null) return;
    await db.rawUpdate(
      'UPDATE notes SET deleted = ?, dirty = ?, body = ? WHERE book_uuid = ?',
      [1, 1, '', bookUuid],
    );
    await db.rawUpdate(
      'UPDATE books SET deleted = ?, dirty = ?, label = ? WHERE uuid = ?',
      [1, 1, const Uuid().v4(), bookUuid],
    );
  }

  // ---------------------------------------------------------------------
  // Sync support
  // ---------------------------------------------------------------------

  Future<List<Book>> getSyncableBooks({DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery(
      'SELECT uuid, label, usn, deleted FROM books WHERE dirty = 1');
    return rows.map(Book.fromRow).toList();
  }

  Future<List<Note>> getSyncableNotes({DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery(
      'SELECT uuid, book_uuid, body, added_on, edited_on, usn, dirty, deleted '
      'FROM notes WHERE dirty = 1');
    return rows.map(Note.fromRow).toList();
  }

  /// Applies a merged (downloaded or just uploaded) book to the local
  /// database.
  ///
  /// [dirty] must be cleared once the local state matches the server, or the
  /// book is re-uploaded on every subsequent sync.
  Future<void> mergeServerBook({
    required String uuid,
    required int usn,
    required String label,
    required bool deleted,
    required bool insert,
    bool dirty = false,
    DatabaseExecutor? txn,
  }) async {
    final db = await _exec(txn);
    if (insert) {
      await insertBook(
        Book(
          uuid: uuid,
          label: label,
          usn: usn,
          deleted: deleted,
          dirty: dirty,
        ),
        txn: db,
      );
    } else {
      await db.rawUpdate(
        'UPDATE books SET usn = ?, label = ?, deleted = ?, dirty = ? WHERE uuid = ?',
        [usn, label, deleted ? 1 : 0, dirty ? 1 : 0, uuid],
      );
    }
  }

  /// Renames a local book that collides with a synced one.
  Future<void> resolveDuplicateBookLabel(String label, String excludeUuid,
      {DatabaseExecutor? txn}) async {
    final newLabel = await resolveBookLabel(label, txn: txn);
    final db = await _exec(txn);
    await db.rawUpdate(
      'UPDATE books SET label = ?, dirty = ? WHERE label = ? AND uuid != ?',
      [newLabel, 1, label, excludeUuid],
    );
  }

  /// Finds a `label_N` suffix that does not collide with existing books.
  Future<String> resolveBookLabel(String label,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    for (var i = 2;; i++) {
      final candidate = '${label}_$i';
      final rows = await db.rawQuery(
          'SELECT count(*) AS c FROM books WHERE label = ?', [candidate]);
      if ((rows.first['c'] as int? ?? 0) == 0) return candidate;
    }
  }

  /// Applies a merged (downloaded or just uploaded) note to the local
  /// database.
  ///
  /// [addedOn] is the server's creation timestamp. It is only written when
  /// positive, so a merge that carries no timestamp never clobbers a good
  /// local one.
  Future<void> mergeServerNote({
    required String uuid,
    required String bookUuid,
    required int usn,
    required String body,
    required int addedOn,
    required int editedOn,
    required bool deleted,
    required bool dirty,
    required bool insert,
    DatabaseExecutor? txn,
  }) async {
    final db = await _exec(txn);
    if (insert) {
      await insertNote(
        Note(
          uuid: uuid,
          bookUuid: bookUuid,
          body: body,
          addedOn: addedOn,
          editedOn: editedOn,
          usn: usn,
          deleted: deleted,
          dirty: dirty,
        ),
        txn: db,
      );
      return;
    }

    final sets = <String>[
      'usn = ?',
      'book_uuid = ?',
      'body = ?',
      'edited_on = ?',
      'deleted = ?',
      'dirty = ?',
    ];
    final args = <Object?>[
      usn,
      bookUuid,
      body,
      editedOn,
      deleted ? 1 : 0,
      dirty ? 1 : 0,
    ];
    if (addedOn > 0) {
      sets.add('added_on = ?');
      args.add(addedOn);
    }
    args.add(uuid);
    await db.rawUpdate(
      'UPDATE notes SET ${sets.join(', ')} WHERE uuid = ?',
      args,
    );
  }

  Future<void> expungeNote(String uuid, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.delete('notes', where: 'uuid = ?', whereArgs: [uuid]);
  }

  Future<bool> isBookDeleted(String uuid, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery(
        'SELECT deleted FROM books WHERE uuid = ?', [uuid]);
    if (rows.isEmpty) return false;
    return (rows.first['deleted'] as int? ?? 0) == 1;
  }

  Future<int> countDirtyNotesInBook(String bookUuid,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery(
      'SELECT count(*) AS c FROM notes WHERE book_uuid = ? AND dirty = 1',
      [bookUuid],
    );
    return rows.first['c'] as int? ?? 0;
  }

  Future<void> markBookDirty(String uuid, {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.rawUpdate('UPDATE books SET dirty = 1 WHERE uuid = ?', [uuid]);
  }

  Future<void> deleteNotesOfBook(String bookUuid,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.rawDelete('DELETE FROM notes WHERE book_uuid = ?', [bookUuid]);
  }

  /// Updates the book_uuid of all notes when a newly created book gets its
  /// real server uuid assigned.
  Future<void> updateNotesBookUuid(String oldUuid, String newUuid,
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    await db.rawUpdate(
      'UPDATE notes SET book_uuid = ? WHERE book_uuid = ?', [newUuid, oldUuid]);
  }

  /// Rewrites a freshly created book with its server-assigned uuid/usn and
  /// clears the dirty flag.
  Future<void> updateBookAfterCreate({
    required String oldUuid,
    required String newUuid,
    required String label,
    required int usn,
    DatabaseExecutor? txn,
  }) async {
    final db = await _exec(txn);
    await db.rawUpdate(
      'UPDATE books SET uuid = ?, usn = ?, dirty = ?, deleted = ?, label = ? WHERE uuid = ?',
      [newUuid, usn, 0, 0, label, oldUuid],
    );
  }

  /// Rewrites a freshly created note with its server-assigned uuid/usn and
  /// clears the dirty flag.
  Future<void> updateNoteAfterCreate({
    required String oldUuid,
    required String newUuid,
    required int usn,
    DatabaseExecutor? txn,
  }) async {
    final db = await _exec(txn);
    await db.rawUpdate(
      'UPDATE notes SET uuid = ?, usn = ?, dirty = ? WHERE uuid = ?',
      [newUuid, usn, 0, oldUuid],
    );
  }

  /// Returns all local books (uuid, usn, dirty) for cleaning during full sync.
  Future<List<({String uuid, int usn, bool dirty})>> getAllBookStates(
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db
        .rawQuery('SELECT uuid, usn, dirty FROM books');
    return rows
        .map((r) => (
              uuid: r['uuid'] as String,
              usn: (r['usn'] as int?) ?? 0,
              dirty: (r['dirty'] as int? ?? 0) == 1,
            ))
        .toList();
  }

  /// Returns all local notes (uuid, usn, dirty) for cleaning during full sync.
  Future<List<({String uuid, int usn, bool dirty})>> getAllNoteStates(
      {DatabaseExecutor? txn}) async {
    final db = await _exec(txn);
    final rows = await db.rawQuery('SELECT uuid, usn, dirty FROM notes');
    return rows
        .map((r) => (
              uuid: r['uuid'] as String,
              usn: (r['usn'] as int?) ?? 0,
              dirty: (r['dirty'] as int? ?? 0) == 1,
            ))
        .toList();
  }

  /// Returns the uuid of the `conflicts` book, creating it if missing.
  Future<String> ensureConflictsBook({DatabaseExecutor? txn}) async {
    final existing = await getBookUUIDByLabel('conflicts', txn: txn);
    if (existing != null) return existing;
    final book = Book(
      uuid: const Uuid().v4(),
      label: 'conflicts',
      usn: 0,
      deleted: false,
      dirty: true,
    );
    await insertBook(book, txn: txn);
    return book.uuid;
  }

  // ---------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------

  /// Full-text search over note bodies, escaping each term as a phrase.
  Future<List<SearchResult>> searchNotes(String query,
      {String? bookLabel, DatabaseExecutor? txn}) async {
    final db = await _exec(txn);

    if (_ftsEnabled) {
      final terms = query
          .split(RegExp(r'\s+'))
          .where((t) => t.isNotEmpty)
          .map((t) => '"$t"')
          .join(' ');
      if (terms.isEmpty) return const [];

      final args = <Object?>[terms];
      var sql = '''
        SELECT notes.uuid, books.label AS book_label,
               snippet(note_fts, 0, '<dnotehl>', '</dnotehl>', '...', 28) AS snippet
        FROM note_fts
        INNER JOIN notes ON notes.rowid = note_fts.rowid
        INNER JOIN books ON notes.book_uuid = books.uuid
        WHERE note_fts MATCH ? AND notes.deleted = 0 AND books.deleted = 0
      ''';
      if (bookLabel != null && bookLabel.isNotEmpty) {
        sql += ' AND books.label = ?';
        args.add(bookLabel);
      }
      try {
        final rows = await db.rawQuery(sql, args);
        return rows
            .map((r) => SearchResult(
                  uuid: r['uuid'] as String,
                  bookLabel: r['book_label'] as String,
                  snippet: r['snippet'] as String? ?? '',
                ))
            .toList();
      } catch (_) {
        // Fall through to LIKE-based search.
      }
    }

    final likeArg = '%$query%';
    var sql = '''
      SELECT notes.uuid, books.label AS book_label, notes.body AS snippet
      FROM notes
      INNER JOIN books ON notes.book_uuid = books.uuid
      WHERE notes.deleted = 0 AND books.deleted = 0 AND notes.body LIKE ?
    ''';
    final args = <Object?>[likeArg];
    if (bookLabel != null && bookLabel.isNotEmpty) {
      sql += ' AND books.label = ?';
      args.add(bookLabel);
    }
    sql += ' ORDER BY notes.added_on DESC LIMIT 200';
    final rows = await db.rawQuery(sql, args);
    return rows
        .map((r) => SearchResult(
              uuid: r['uuid'] as String,
              bookLabel: r['book_label'] as String,
              snippet: r['snippet'] as String? ?? '',
            ))
        .toList();
  }
}