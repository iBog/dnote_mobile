import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:dnote_mobile/database/database_helper.dart';

/// The `notes` table shipped without a single index, so every lookup was a
/// full table scan and a sync did one per note the server sent. These guard
/// the migration that added them and check the planner actually uses them.
void main() {
  late Database db;
  final helper = DatabaseHelper.instance;

  setUpAll(sqfliteFfiInit);

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(inMemoryDatabasePath);
    // The v1 shape: tables, no indexes on notes.
    await db.execute('''
      CREATE TABLE books (uuid text PRIMARY KEY, label text NOT NULL,
        dirty bool DEFAULT false, usn int DEFAULT 0 NOT NULL,
        deleted bool DEFAULT false)''');
    await db.execute('''
      CREATE TABLE system (key string NOT NULL, value text NOT NULL)''');
    await db.execute('''
      CREATE TABLE notes (uuid text NOT NULL, book_uuid text NOT NULL,
        body text NOT NULL, added_on integer NOT NULL,
        edited_on integer DEFAULT 0, dirty bool DEFAULT false,
        usn int DEFAULT 0 NOT NULL, deleted bool DEFAULT false)''');
  });

  tearDown(() => db.close());

  Future<Set<String>> indexesOn(String table) async {
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'index' AND tbl_name = ?",
      [table],
    );
    return rows.map((r) => r['name'] as String).toSet();
  }

  Future<String> planFor(String sql) async {
    final rows = await db.rawQuery('EXPLAIN QUERY PLAN $sql');
    return rows.map((r) => r['detail']).join(' | ');
  }

  test('notes has no index before the migration', () async {
    expect(await indexesOn('notes'), isEmpty);
    expect(await planFor("SELECT * FROM notes WHERE uuid = 'x'"),
        contains('SCAN notes'));
  });

  group('after upgrading to v3', () {
    setUp(() async {
      await helper.upgradeSchema(db, 1);
      // Enough rows that the planner prefers an index over a scan.
      final batch = db.batch();
      for (var i = 0; i < 300; i++) {
        batch.insert('notes', {
          'uuid': 'n$i',
          'book_uuid': 'b${i % 5}',
          'body': 'body $i',
          'added_on': 1700000000000000000 + i,
          'edited_on': 0,
          'usn': 1,
          'dirty': i == 7 ? 1 : 0,
          'deleted': 0,
        });
      }
      await batch.commit(noResult: true);
      await db.execute('ANALYZE');
    });

    test('creates the three note indexes', () async {
      expect(
        await indexesOn('notes'),
        containsAll(['idx_notes_uuid', 'idx_notes_book', 'idx_notes_dirty']),
      );
    });

    test('is idempotent', () async {
      await helper.upgradeSchema(db, 1);
      expect(await indexesOn('notes'), hasLength(3));
    });

    test('uuid lookup uses the index instead of scanning', () async {
      final plan = await planFor(
          "SELECT * FROM notes WHERE uuid = 'n42' AND deleted = 0");
      expect(plan, contains('idx_notes_uuid'));
      expect(plan, isNot(contains('SCAN notes')));
    });

    test('uuid update uses the index instead of scanning', () async {
      final plan =
          await planFor("UPDATE notes SET body = 'z' WHERE uuid = 'n42'");
      expect(plan, contains('idx_notes_uuid'));
      expect(plan, isNot(contains('SCAN notes')));
    });

    test('notes of a book are read in order without a temp b-tree', () async {
      final plan = await planFor('SELECT * FROM notes '
          "WHERE book_uuid = 'b1' AND deleted = 0 ORDER BY added_on ASC");
      expect(plan, contains('idx_notes_book'));
      expect(plan, isNot(contains('TEMP B-TREE')));
    });

    test('the dirty scan uses the partial index', () async {
      final plan = await planFor('SELECT * FROM notes WHERE dirty = 1');
      // "SCAN notes USING INDEX idx_notes_dirty" is the optimal plan here:
      // the partial index holds only the dirty rows, so walking all of it is
      // cheaper than seeking. What must not happen is a bare table scan.
      expect(plan, contains('idx_notes_dirty'));
      expect(plan, isNot(matches(RegExp(r'SCAN notes(?! USING)'))));
    });

    test('the book listing no longer builds a transient index', () async {
      final plan = await planFor(
        'SELECT books.uuid, count(notes.uuid) FROM books '
        'LEFT JOIN notes ON notes.book_uuid = books.uuid '
        'AND notes.deleted = false '
        'WHERE books.deleted = false GROUP BY books.uuid',
      );
      expect(plan, contains('idx_notes_book'));
      expect(plan, isNot(contains('AUTOMATIC')));
    });

    test('indexed lookups still return the right rows', () async {
      await db.insert('books', {
        'uuid': 'b1',
        'label': 'journal',
        'usn': 1,
        'dirty': 0,
        'deleted': 0,
      });
      final note = await helper.getActiveNote('n42', txn: db);
      expect(note?.body, 'body 42');
      expect(await helper.countDirtyNotesInBook('b2', txn: db), 1);
    });
  });
}
