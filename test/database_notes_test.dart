import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:dnote_mobile/database/database_helper.dart';

/// Covers the note lookups/mutations that are keyed by uuid rather than by
/// SQLite rowid, plus the `system` key uniqueness.
void main() {
  late Database db;
  final helper = DatabaseHelper.instance;

  setUpAll(sqfliteFfiInit);

  Future<void> createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE books (uuid text PRIMARY KEY, label text NOT NULL,
        dirty bool DEFAULT false, usn int DEFAULT 0 NOT NULL,
        deleted bool DEFAULT false)''');
    await db.execute('''
      CREATE TABLE notes (uuid text NOT NULL, book_uuid text NOT NULL,
        body text NOT NULL, added_on integer NOT NULL,
        edited_on integer DEFAULT 0, dirty bool DEFAULT false,
        usn int DEFAULT 0 NOT NULL, deleted bool DEFAULT false)''');
    await db.execute('''
      CREATE TABLE system (key string NOT NULL, value text NOT NULL)''');
  }

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await createSchema(db);
    await db
        .execute('CREATE UNIQUE INDEX idx_system_key ON system(key)');
    await db.insert('books',
        {'uuid': 'b1', 'label': 'journal', 'usn': 1, 'dirty': 0, 'deleted': 0});
    await db.insert('books',
        {'uuid': 'b2', 'label': 'work', 'usn': 2, 'dirty': 0, 'deleted': 0});
  });

  tearDown(() => db.close());

  Future<void> addNote(String uuid, String body,
      {String book = 'b1', int deleted = 0}) {
    return db.insert('notes', {
      'uuid': uuid,
      'book_uuid': book,
      'body': body,
      'added_on': 1700000000000000000,
      'edited_on': 0,
      'usn': 1,
      'dirty': 0,
      'deleted': deleted,
    });
  }

  Future<String> bodyOf(String uuid) async => (await db.query('notes',
      columns: ['body'], where: 'uuid = ?', whereArgs: [uuid]))
      .first['body'] as String;

  group('getActiveNote', () {
    test('joins the book label so the editor can show it', () async {
      await addNote('n1', 'hello');
      final note = await helper.getActiveNote('n1', txn: db);
      expect(note, isNotNull);
      expect(note!.bookLabel, 'journal');
      expect(note.body, 'hello');
    });

    test('returns null for a deleted note', () async {
      await addNote('n1', '', deleted: 1);
      expect(await helper.getActiveNote('n1', txn: db), isNull);
    });

    test('returns null for an unknown uuid', () async {
      expect(await helper.getActiveNote('nope', txn: db), isNull);
    });
  });

  group('uuid-keyed mutations', () {
    // A rowid is recycled after a DELETE, so keying an edit by position could
    // land on a different note. These pin the identity to the uuid.
    test('updateNoteContent only touches the addressed note', () async {
      await addNote('n1', 'first');
      await addNote('n2', 'second');

      await helper.updateNoteContent('n2', 'rewritten', txn: db);

      expect(await bodyOf('n1'), 'first');
      expect(await bodyOf('n2'), 'rewritten');
      final row = (await db
              .query('notes', where: 'uuid = ?', whereArgs: ['n2']))
          .first;
      expect(row['dirty'], 1);
      expect(row['edited_on'], greaterThan(0));
    });

    test('survives a recycled rowid', () async {
      await addNote('n1', 'first');
      await addNote('n2', 'second');
      // Free n1's rowid, then let a new note claim it.
      await helper.expungeNote('n1', txn: db);
      await addNote('n3', 'third');

      await helper.updateNoteContent('n2', 'rewritten', txn: db);

      expect(await bodyOf('n2'), 'rewritten');
      expect(await bodyOf('n3'), 'third');
    });

    test('moveNote retargets the addressed note only', () async {
      await addNote('n1', 'first');
      await addNote('n2', 'second');

      await helper.moveNote('n2', 'b2', txn: db);

      final moved =
          (await db.query('notes', where: 'uuid = ?', whereArgs: ['n2'])).first;
      final untouched =
          (await db.query('notes', where: 'uuid = ?', whereArgs: ['n1'])).first;
      expect(moved['book_uuid'], 'b2');
      expect(moved['dirty'], 1);
      expect(untouched['book_uuid'], 'b1');
    });
  });

  group('searchNotes (LIKE fallback)', () {
    test('returns note uuids and skips deleted notes and books', () async {
      await addNote('n1', 'needle in here');
      await addNote('n2', 'needle too', deleted: 1);
      await addNote('n3', 'needle in a dead book', book: 'b2');
      await db.update('books', {'deleted': 1},
          where: 'uuid = ?', whereArgs: ['b2']);

      final results = await helper.searchNotes('needle', txn: db);

      expect(results.map((r) => r.uuid), ['n1']);
      expect(results.single.bookLabel, 'journal');
    });

    test('honours the book filter', () async {
      await addNote('n1', 'needle here');
      await addNote('n2', 'needle there', book: 'b2');

      final results =
          await helper.searchNotes('needle', bookLabel: 'work', txn: db);

      expect(results.map((r) => r.uuid), ['n2']);
    });
  });

  group('upsertSystem', () {
    test('never duplicates a key', () async {
      await helper.upsertSystem('last_max_usn', '1', txn: db);
      await helper.upsertSystem('last_max_usn', '2', txn: db);
      await helper.upsertSystem('last_max_usn', '3', txn: db);

      final rows = await db.query('system', where: 'key = ?',
          whereArgs: ['last_max_usn']);
      expect(rows, hasLength(1));
      expect(await helper.getSystemString('last_max_usn', txn: db), '3');
    });
  });

  group('schema migration to v2', () {
    test('dedupes system keys and keeps the newest value', () async {
      // Roll `system` back to its v1 shape: no unique index on the key.
      await db.execute('DROP INDEX idx_system_key');
      // What the old non-atomic read-then-write upsert could leave behind.
      await db.insert('system', {'key': 'last_max_usn', 'value': '1'});
      await db.insert('system', {'key': 'last_max_usn', 'value': '7'});
      await db.insert('system', {'key': 'email', 'value': 'a@b.c'});

      await helper.upgradeSchema(db, 1);

      expect(
        await db
            .query('system', where: 'key = ?', whereArgs: ['last_max_usn']),
        hasLength(1),
      );
      expect(await helper.getSystemString('last_max_usn', txn: db), '7');
      expect(await helper.getSystemString('email', txn: db), 'a@b.c');

      // The index the migration created keeps the duplicate from coming back.
      await helper.upsertSystem('last_max_usn', '8', txn: db);
      expect(
        await db
            .query('system', where: 'key = ?', whereArgs: ['last_max_usn']),
        hasLength(1),
      );
      expect(await helper.getSystemString('last_max_usn', txn: db), '8');
    });
  });
}
