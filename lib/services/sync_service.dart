import 'package:sqflite/sqflite.dart';

import '../api/dio_api.dart';
import '../database/database_helper.dart';
import '../models/book.dart';
import '../models/note.dart';
import '../models/sync_models.dart';
import '../utils/app_logger.dart';
import '../utils/conflict_resolver.dart' as conflict;

class NotLoggedInException implements Exception {}

class SyncCancelledException implements Exception {}

/// Result of a sync run.
class SyncResult {
  final int downloadedBooks;
  final int downloadedNotes;
  final int uploadedBooks;
  final int uploadedNotes;

  const SyncResult({
    required this.downloadedBooks,
    required this.downloadedNotes,
    required this.uploadedBooks,
    required this.uploadedNotes,
  });

  bool get changedSomething =>
      downloadedBooks > 0 ||
      downloadedNotes > 0 ||
      uploadedBooks > 0 ||
      uploadedNotes > 0;
}

class _SyncList {
  final Map<String, SyncFragmentNote> notes;
  final Map<String, SyncFragmentBook> books;
  final Set<String> expungedNotes;
  final Set<String> expungedBooks;
  final int maxUsn;
  final int userMaxUsn;
  final int maxCurrentTime;

  const _SyncList({
    required this.notes,
    required this.books,
    required this.expungedNotes,
    required this.expungedBooks,
    required this.maxUsn,
    required this.userMaxUsn,
    required this.maxCurrentTime,
  });
}

class _MergeCounts {
  final int books;
  final int notes;
  const _MergeCounts(this.books, this.notes);
}

class _UploadResult {
  final bool isBehind;
  final int books;
  final int notes;
  const _UploadResult({required this.isBehind, required this.books, required this.notes});
}

class _MergeReport {
  final String body;
  final String bookUuid;
  final int editedOn;
  const _MergeReport({
    required this.body,
    required this.bookUuid,
    required this.editedOn,
  });
}

/// Replicates the sync behaviour of the original Dnote client
/// (`dnote sync`): incremental/full sync of fragments, local merge with
/// conflict resolution, and upload of dirty books/notes using the v3 API.
class SyncService {
  final DatabaseHelper db;
  final DioApi api;

  SyncService({required this.db, required this.api});

  Future<SyncResult> sync({
    bool full = false,
    Future<bool> Function(int books, int notes)? confirmEmptyServerUpload,
  }) async {
    logger.i('sync: start (full=$full)');
    final sessionKey = await db.getSystemString(SystemKeys.sessionToken);
    if (sessionKey == null || sessionKey.isEmpty) {
      throw NotLoggedInException();
    }
    api.configure(sessionKey: sessionKey);

    var lastSyncAt = await db.getSystemInt(SystemKeys.lastSyncTime) ?? 0;
    var lastMaxUsn = await db.getSystemInt(SystemKeys.lastMaxUsn) ?? 0;

    final syncState = await api.getSyncState();
    logger.i('sync: server maxUsn=${syncState.maxUsn} '
        'fullSyncBefore=${syncState.fullSyncBefore} '
        'local lastMaxUsn=$lastMaxUsn lastSyncAt=$lastSyncAt');

    final bookCount = await db.countActiveBooks();
    final noteCount = await db.countActiveNotes();

    // The server is empty but we have data locally (e.g. the user switched
    // servers). Ask before uploading everything.
    if (syncState.maxUsn == 0 &&
        lastMaxUsn > 0 &&
        (bookCount > 0 || noteCount > 0)) {
      final confirmed = confirmEmptyServerUpload != null
          ? await confirmEmptyServerUpload(bookCount, noteCount)
          : false;
      if (!confirmed) throw SyncCancelledException();
      await db.prepareEmptyServerSync();
      lastMaxUsn = 0;
    }

    // A full sync was requested by the server (FullSyncBefore) and the client
    // is ahead - prepare local data for upload to avoid orphaning notes.
    if (!full &&
        lastSyncAt < syncState.fullSyncBefore &&
        lastMaxUsn > syncState.maxUsn) {
      await db.prepareEmptyServerSync();
      lastMaxUsn = 0;
    }

    var downloadedBooks = 0;
    var downloadedNotes = 0;

    if (full || lastSyncAt < syncState.fullSyncBefore) {
      final res = await _fullSync(afterUsn: 0);
      downloadedBooks = res.books;
      downloadedNotes = res.notes;
    } else if (lastMaxUsn != syncState.maxUsn) {
      final res = await _stepSync(afterUsn: lastMaxUsn);
      downloadedBooks = res.books;
      downloadedNotes = res.notes;
    } else {
      await db.upsertSystem(
          SystemKeys.lastSyncTime, syncState.currentTime.toString());
    }

    var uploaded = await _sendChanges();

    // If the server got ahead of the client during upload, do a follow-up
    // step sync and send changes again.
    if (uploaded.isBehind) {
      final newLastMaxUsn = await db.getSystemInt(SystemKeys.lastMaxUsn) ?? 0;
      final res = await _stepSync(afterUsn: newLastMaxUsn);
      downloadedBooks += res.books;
      downloadedNotes += res.notes;
      uploaded = await _sendChanges();
    }

    logger.i('sync: done downloadedBooks=$downloadedBooks '
        'downloadedNotes=$downloadedNotes uploadedBooks=${uploaded.books} '
        'uploadedNotes=${uploaded.notes}');
    return SyncResult(
      downloadedBooks: downloadedBooks,
      downloadedNotes: downloadedNotes,
      uploadedBooks: uploaded.books,
      uploadedNotes: uploaded.notes,
    );
  }

  // ---------------------------------------------------------------------
  // Downloading fragments
  // ---------------------------------------------------------------------

  Future<List<SyncFragment>> _getSyncFragments(int afterUsn) async {
    final buf = <SyncFragment>[];
    var nextAfterUsn = afterUsn;
    while (true) {
      final frag = await api.getSyncFragment(nextAfterUsn);
      buf.add(frag);
      nextAfterUsn = frag.fragMaxUsn;
      if (nextAfterUsn == 0) break;
    }
    return buf;
  }

  Future<_SyncList> _getSyncList(int afterUsn) async {
    final fragments = await _getSyncFragments(afterUsn);
    return _processFragments(fragments);
  }

  _SyncList _processFragments(List<SyncFragment> fragments) {
    final notes = <String, SyncFragmentNote>{};
    final books = <String, SyncFragmentBook>{};
    final expungedNotes = <String>{};
    final expungedBooks = <String>{};
    var maxUsn = 0;
    var userMaxUsn = 0;
    var maxCurrentTime = 0;

    for (final fragment in fragments) {
      for (final note in fragment.notes) {
        notes[note.uuid] = note;
      }
      for (final book in fragment.books) {
        books[book.uuid] = book;
      }
      expungedBooks.addAll(fragment.expungedBooks);
      expungedNotes.addAll(fragment.expungedNotes);
      if (fragment.fragMaxUsn > maxUsn) maxUsn = fragment.fragMaxUsn;
      if (fragment.userMaxUsn > userMaxUsn) userMaxUsn = fragment.userMaxUsn;
      if (fragment.currentTime > maxCurrentTime) {
        maxCurrentTime = fragment.currentTime;
      }
    }

    return _SyncList(
      notes: notes,
      books: books,
      expungedNotes: expungedNotes,
      expungedBooks: expungedBooks,
      maxUsn: maxUsn,
      userMaxUsn: userMaxUsn,
      maxCurrentTime: maxCurrentTime,
    );
  }

  // ---------------------------------------------------------------------
  // Merging (downloaded data)
  // ---------------------------------------------------------------------

  Future<_MergeCounts> _fullSync({required int afterUsn}) async {
    final list = await _getSyncList(afterUsn);
    final dbConn = await db.database;
    var bookCount = 0;
    var noteCount = 0;
    await dbConn.transaction((txn) async {
      await _cleanLocalNotes(txn, list);
      await _cleanLocalBooks(txn, list);

      for (final note in list.notes.values) {
        await _fullSyncNote(txn, note);
        noteCount++;
      }
      for (final book in list.books.values) {
        await _fullSyncBook(txn, book);
        bookCount++;
      }
      for (final uuid in list.expungedNotes) {
        await _syncDeleteNote(txn, uuid);
      }
      for (final uuid in list.expungedBooks) {
        await _syncDeleteBook(txn, uuid);
      }
      await _saveSyncState(
          txn, list.maxCurrentTime, list.maxUsn, list.userMaxUsn);
    });
    return _MergeCounts(bookCount, noteCount);
  }

  Future<_MergeCounts> _stepSync({required int afterUsn}) async {
    final list = await _getSyncList(afterUsn);
    final dbConn = await db.database;
    var bookCount = 0;
    var noteCount = 0;
    await dbConn.transaction((txn) async {
      for (final note in list.notes.values) {
        await _stepSyncNote(txn, note);
        noteCount++;
      }
      for (final book in list.books.values) {
        await _stepSyncBook(txn, book);
        bookCount++;
      }
      for (final uuid in list.expungedNotes) {
        await _syncDeleteNote(txn, uuid);
      }
      for (final uuid in list.expungedBooks) {
        await _syncDeleteBook(txn, uuid);
      }
      await _saveSyncState(
          txn, list.maxCurrentTime, list.maxUsn, list.userMaxUsn);
    });
    return _MergeCounts(bookCount, noteCount);
  }

  Future<void> _stepSyncBook(DatabaseExecutor txn, SyncFragmentBook b) async {
    final local = await db.getBookByUUID(b.uuid, txn: txn);
    await _mergeBook(txn, b, insert: local == null);
  }

  Future<void> _mergeBook(
    DatabaseExecutor txn,
    SyncFragmentBook b, {
    required bool insert,
  }) async {
    // If a book with the same label exists locally, rename it and mark dirty.
    final labelUuid = await db.getBookUUIDByLabel(b.label, txn: txn);
    if (labelUuid != null && labelUuid != b.uuid) {
      await db.resolveDuplicateBookLabel(b.label, b.uuid, txn: txn);
    }
    await db.mergeServerBook(
      uuid: b.uuid,
      usn: b.usn,
      label: b.label,
      deleted: b.deleted,
      insert: insert,
      txn: txn,
    );
  }

  Future<void> _fullSyncBook(DatabaseExecutor txn, SyncFragmentBook b) async {
    final local = await db.getBookByUUID(b.uuid, txn: txn);
    if (local == null) {
      await _mergeBook(txn, b, insert: true);
    } else if (b.usn > local.usn) {
      await _mergeBook(txn, b, insert: false);
    }
  }

  Future<void> _stepSyncNote(DatabaseExecutor txn, SyncFragmentNote n) async {
    final local = await db.getNoteByUUID(n.uuid, txn: txn);
    if (local == null) {
      final bookDeleted = await db.isBookDeleted(n.bookUuid, txn: txn);
      if (!bookDeleted) {
        await db.mergeServerNote(
          uuid: n.uuid,
          bookUuid: n.bookUuid,
          usn: n.usn,
          body: n.body,
          editedOn: n.editedOn,
          deleted: n.deleted,
          dirty: false,
          insert: true,
          txn: txn,
        );
      }
    } else {
      await _mergeNote(txn, n, local);
    }
  }

  Future<void> _fullSyncNote(DatabaseExecutor txn, SyncFragmentNote n) async {
    final local = await db.getNoteByUUID(n.uuid, txn: txn);
    if (local == null) {
      await db.mergeServerNote(
        uuid: n.uuid,
        bookUuid: n.bookUuid,
        usn: n.usn,
        body: n.body,
        editedOn: n.editedOn,
        deleted: n.deleted,
        dirty: false,
        insert: true,
        txn: txn,
      );
    } else if (n.usn > local.usn) {
      await _mergeNote(txn, n, local);
    }
  }

  Future<void> _mergeNote(
    DatabaseExecutor txn,
    SyncFragmentNote n,
    Note local,
  ) async {
    final bookDeleted = await db.isBookDeleted(n.bookUuid, txn: txn);
    if (bookDeleted) return;

    // If the local copy is deleted and the server edited it, override with
    // the server values and clear the dirty flag.
    if (local.deleted) {
      await db.mergeServerNote(
        uuid: n.uuid,
        bookUuid: n.bookUuid,
        usn: n.usn,
        body: n.body,
        editedOn: n.editedOn,
        deleted: n.deleted,
        dirty: false,
        insert: false,
        txn: txn,
      );
      return;
    }

    final mr = await _mergeNoteFields(txn, local, n);
    await db.mergeServerNote(
      uuid: n.uuid,
      bookUuid: mr.bookUuid,
      usn: n.usn,
      body: mr.body,
      editedOn: mr.editedOn,
      deleted: n.deleted,
      dirty: false,
      insert: false,
      txn: txn,
    );
  }

  Future<_MergeReport> _mergeNoteFields(
    DatabaseExecutor txn,
    Note local,
    SyncFragmentNote server,
  ) async {
    if (!local.dirty) {
      return _MergeReport(
        body: server.body,
        bookUuid: server.bookUuid,
        editedOn: server.editedOn,
      );
    }

    var body = conflict.reportBodyConflict(local.body, server.body);
    var bookUuid = server.bookUuid;

    if (server.bookUuid != local.bookUuid) {
      final localBook = await db.getBookByUUID(local.bookUuid, txn: txn);
      final serverBook = await db.getBookByUUID(server.bookUuid, txn: txn);
      body = conflict.reportBookConflict(
        body,
        localBook?.label ?? local.bookUuid,
        serverBook?.label ?? server.bookUuid,
      );
      bookUuid = await db.ensureConflictsBook(txn: txn);
    }

    return _MergeReport(
      body: body,
      bookUuid: bookUuid,
      editedOn: local.editedOn > server.editedOn
          ? local.editedOn
          : server.editedOn,
    );
  }

  Future<void> _syncDeleteNote(DatabaseExecutor txn, String uuid) async {
    final local = await db.getNoteByUUID(uuid, txn: txn);
    if (local == null) return;
    if (!local.dirty) {
      await db.expungeNote(uuid, txn: txn);
    }
  }

  Future<void> _syncDeleteBook(DatabaseExecutor txn, String uuid) async {
    final local = await db.getBookByUUID(uuid, txn: txn);
    if (local == null) return;
    if (local.dirty) return;

    final dirtyNotes = await db.countDirtyNotesInBook(uuid, txn: txn);
    if (dirtyNotes > 0) {
      // The book has local changes; re-upload it later to un-delete it.
      await db.markBookDirty(uuid, txn: txn);
      return;
    }

    await db.deleteNotesOfBook(uuid, txn: txn);
    await db.expungeBook(uuid, txn: txn);
  }

  Future<void> _cleanLocalNotes(DatabaseExecutor txn, _SyncList list) async {
    final states = await db.getAllNoteStates(txn: txn);
    for (final s in states) {
      final inList =
          list.notes.containsKey(s.uuid) || list.expungedNotes.contains(s.uuid);
      if (!inList && (!s.dirty || s.usn != 0)) {
        await db.expungeNote(s.uuid, txn: txn);
      }
    }
  }

  Future<void> _cleanLocalBooks(DatabaseExecutor txn, _SyncList list) async {
    final states = await db.getAllBookStates(txn: txn);
    for (final s in states) {
      final inList =
          list.books.containsKey(s.uuid) || list.expungedBooks.contains(s.uuid);
      if (!inList && (!s.dirty || s.usn != 0)) {
        await db.expungeBook(s.uuid, txn: txn);
      }
    }
  }

  Future<void> _saveSyncState(
    DatabaseExecutor txn,
    int serverTime,
    int serverMaxUsn,
    int userMaxUsn,
  ) async {
    if (serverMaxUsn > 0) {
      await db.upsertSystem(SystemKeys.lastMaxUsn, serverMaxUsn.toString(),
          txn: txn);
    } else if (userMaxUsn == 0) {
      await db.upsertSystem(SystemKeys.lastMaxUsn, '0', txn: txn);
    }
    await db.upsertSystem(SystemKeys.lastSyncTime, serverTime.toString(),
        txn: txn);
  }

  // ---------------------------------------------------------------------
  // Uploading dirty data
  // ---------------------------------------------------------------------

  Future<_UploadResult> _sendChanges() async {
    var isBehind = false;
    var uploadedBooks = 0;
    var uploadedNotes = 0;

    final books = await db.getSyncableBooks();
    for (final book in books) {
      var respUsn = 0;
      try {
        if (book.usn == 0) {
          if (book.deleted) {
            await db.expungeBook(book.uuid);
            continue;
          }
          final resp = await api.createBook(book.label);
          final serverBook = Book.fromServerJson(resp);
          await db.updateNotesBookUuid(book.uuid, serverBook.uuid);
          await db.updateBookAfterCreate(
            oldUuid: book.uuid,
            newUuid: serverBook.uuid,
            label: serverBook.label,
            usn: serverBook.usn,
          );
          respUsn = serverBook.usn;
          uploadedBooks++;
        } else if (book.deleted) {
          final resp = await api.deleteBook(book.uuid);
          await db.expungeBook(book.uuid);
          respUsn = (resp['usn'] as num?)?.toInt() ?? 0;
        } else {
          final resp = await api.updateBook(book.uuid, book.label);
          final serverBook = Book.fromServerJson(resp);
          await db.mergeServerBook(
            uuid: book.uuid,
            usn: serverBook.usn,
            label: serverBook.label,
            deleted: false,
            insert: false,
          );
          respUsn = serverBook.usn;
          uploadedBooks++;
        }
      } catch (e) {
        logger.w('sync: book upload failed (${book.uuid})', error: e);
        isBehind = true;
        continue;
      }

      final lastMaxUsn = await db.getSystemInt(SystemKeys.lastMaxUsn) ?? 0;
      if (respUsn == lastMaxUsn + 1) {
        await db.upsertSystem(
            SystemKeys.lastMaxUsn, (lastMaxUsn + 1).toString());
      } else {
        isBehind = true;
      }
    }

    final notes = await db.getSyncableNotes();
    for (final note in notes) {
      var respUsn = 0;
      try {
        if (note.usn == 0) {
          if (note.deleted) {
            await db.expungeNote(note.uuid);
            continue;
          }
          final resp = await api.createNote(note.bookUuid, note.body);
          final serverUuid = resp['uuid'] as String? ?? note.uuid;
          final serverUsn = (resp['usn'] as num?)?.toInt() ?? 0;
          await db.updateNoteAfterCreate(
            oldUuid: note.uuid,
            newUuid: serverUuid,
            usn: serverUsn,
          );
          respUsn = serverUsn;
          uploadedNotes++;
        } else if (note.deleted) {
          final resp = await api.deleteNote(note.uuid);
          await db.expungeNote(note.uuid);
          respUsn = (resp['usn'] as num?)?.toInt() ?? 0;
        } else {
          final resp = await api.updateNote(note.uuid, note.bookUuid, note.body);
          final serverUsn = (resp['usn'] as num?)?.toInt() ?? 0;
          await db.mergeServerNote(
            uuid: note.uuid,
            bookUuid: note.bookUuid,
            usn: serverUsn,
            body: note.body,
            editedOn: note.editedOn,
            deleted: false,
            dirty: false,
            insert: false,
          );
          respUsn = serverUsn;
          uploadedNotes++;
        }
      } catch (e) {
        logger.w('sync: note upload failed (${note.uuid})', error: e);
        isBehind = true;
        continue;
      }

      final lastMaxUsn = await db.getSystemInt(SystemKeys.lastMaxUsn) ?? 0;
      if (respUsn == lastMaxUsn + 1) {
        await db.upsertSystem(
            SystemKeys.lastMaxUsn, (lastMaxUsn + 1).toString());
      } else {
        isBehind = true;
      }
    }

    return _UploadResult(
        isBehind: isBehind, books: uploadedBooks, notes: uploadedNotes);
  }
}