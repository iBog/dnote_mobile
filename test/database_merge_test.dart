import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:dnote_mobile/database/database_helper.dart';

/// Exercises the merge helpers against an in-memory database.
///
/// `DatabaseHelper` resolves every statement against the executor passed as
/// `txn`, so these run without touching path_provider or the real db file.
void main() {
  late Database db;
  final helper = DatabaseHelper.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    await db.execute('''
      CREATE TABLE books (uuid text PRIMARY KEY, label text NOT NULL,
        dirty bool DEFAULT false, usn int DEFAULT 0 NOT NULL,
        deleted bool DEFAULT false)''');
    await db.execute('''
      CREATE TABLE notes (uuid text NOT NULL, book_uuid text NOT NULL,
        body text NOT NULL, added_on integer NOT NULL,
        edited_on integer DEFAULT 0, dirty bool DEFAULT false,
        usn int DEFAULT 0 NOT NULL, deleted bool DEFAULT false)''');
  });

  tearDown(() => db.close());

  Future<Map<String, Object?>> book(String uuid) async =>
      (await db.query('books', where: 'uuid = ?', whereArgs: [uuid])).first;

  Future<Map<String, Object?>> note(String uuid) async =>
      (await db.query('notes', where: 'uuid = ?', whereArgs: [uuid])).first;

  group('mergeServerBook', () {
    test('clears dirty so the book is not re-uploaded on every sync', () async {
      await db.insert('books', {
        'uuid': 'b1',
        'label': 'renamed',
        'usn': 7,
        'dirty': 1,
        'deleted': 0,
      });

      await helper.mergeServerBook(
        uuid: 'b1',
        usn: 8,
        label: 'renamed',
        deleted: false,
        dirty: false,
        insert: false,
        txn: db,
      );

      final row = await book('b1');
      expect(row['dirty'], 0);
      expect(row['usn'], 8);
      expect(row['label'], 'renamed');
    });

    test('inserts with the requested dirty flag', () async {
      await helper.mergeServerBook(
        uuid: 'b2',
        usn: 3,
        label: 'fresh',
        deleted: false,
        insert: true,
        txn: db,
      );
      expect((await book('b2'))['dirty'], 0);
    });
  });

  group('mergeServerNote', () {
    const serverAdded = 1700000000000000000;
    const laterAdded = 1800000000000000000;
    const edited = 1810000000000000000;

    test('stores the server creation timestamp on insert', () async {
      await helper.mergeServerNote(
        uuid: 'n1',
        bookUuid: 'b1',
        usn: 3,
        body: 'hello',
        addedOn: serverAdded,
        editedOn: 0,
        deleted: false,
        dirty: false,
        insert: true,
        txn: db,
      );
      expect((await note('n1'))['added_on'], serverAdded);
    });

    test('updates the timestamp when the server sends one', () async {
      await helper.mergeServerNote(
        uuid: 'n1',
        bookUuid: 'b1',
        usn: 3,
        body: 'hello',
        addedOn: serverAdded,
        editedOn: 0,
        deleted: false,
        dirty: false,
        insert: true,
        txn: db,
      );
      await helper.mergeServerNote(
        uuid: 'n1',
        bookUuid: 'b1',
        usn: 4,
        body: 'hello again',
        addedOn: laterAdded,
        editedOn: edited,
        deleted: false,
        dirty: false,
        insert: false,
        txn: db,
      );

      final row = await note('n1');
      expect(row['added_on'], laterAdded);
      expect(row['body'], 'hello again');
      expect(row['dirty'], 0);
    });

    test('keeps the stored timestamp when the merge carries none', () async {
      await helper.mergeServerNote(
        uuid: 'n1',
        bookUuid: 'b1',
        usn: 3,
        body: 'hello',
        addedOn: serverAdded,
        editedOn: 0,
        deleted: false,
        dirty: false,
        insert: true,
        txn: db,
      );
      await helper.mergeServerNote(
        uuid: 'n1',
        bookUuid: 'b1',
        usn: 5,
        body: 'third',
        addedOn: 0,
        editedOn: edited,
        deleted: false,
        dirty: false,
        insert: false,
        txn: db,
      );

      final row = await note('n1');
      expect(row['added_on'], serverAdded);
      expect(row['body'], 'third');
    });
  });
}
