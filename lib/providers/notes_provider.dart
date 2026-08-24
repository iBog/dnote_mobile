import 'package:flutter/foundation.dart';

import '../api/dio_api.dart';
import '../database/database_helper.dart';
import '../models/book.dart';
import '../models/note.dart';
import '../services/sync_service.dart';
import 'session_provider.dart';

/// Holds the books / notes shown in the UI and performs local CRUD operations
/// plus syncing with a Dnote server.
class NotesProvider extends ChangeNotifier {
  final DatabaseHelper db;
  final DioApi api;
  final SyncService syncService;
  final SessionProvider sessionProvider;

  NotesProvider({
    required this.db,
    required this.api,
    required this.syncService,
    required this.sessionProvider,
  });

  List<Book> _books = [];
  bool _loadingBooks = false;

  Book? _currentBook;
  List<Note> _notes = [];

  List<SearchResult>? _searchResults;

  bool _syncing = false;
  String? _syncError;
  String? _lastSyncMessage;
  String? _lastSyncTime;

  List<Book> get books => _books;
  bool get loadingBooks => _loadingBooks;

  Book? get currentBook => _currentBook;
  List<Note> get notes => _notes;

  List<SearchResult>? get searchResults => _searchResults;

  bool get syncing => _syncing;
  String? get syncError => _syncError;
  String? get lastSyncMessage => _lastSyncMessage;
  String? get lastSyncTime => _lastSyncTime;

  // ---------------------------------------------------------------------
  // Books
  // ---------------------------------------------------------------------

  Future<void> loadBooks() async {
    _loadingBooks = true;
    notifyListeners();
    _books = await db.getBooks();
    _loadingBooks = false;
    notifyListeners();
  }

  Future<void> openBook(String uuid) async {
    _currentBook = await db.getBookByUUID(uuid);
    _notes = await db.getNotes(uuid);
    notifyListeners();
  }

  Future<void> refreshCurrentNotes() async {
    final book = _currentBook;
    if (book != null) {
      _notes = await db.getNotes(book.uuid);
      notifyListeners();
    }
  }

  Future<void> renameBook(String uuid, String label) async {
    await db.renameBook(uuid, label);
    await loadBooks();
  }

  Future<void> createBook(String label) async {
    await db.ensureBook(label);
    await loadBooks();
  }

  Future<void> deleteBook(String label) async {
    await db.removeBookByLabel(label);
    await loadBooks();
  }

  // ---------------------------------------------------------------------
  // Notes
  // ---------------------------------------------------------------------

  Future<Note> addNote(String bookLabel, String body) async {
    final note = await db.addNote(bookLabel, body);
    await loadBooks();
    await refreshCurrentNotes();
    return note;
  }

  Future<void> updateNote(String uuid, String body) async {
    await db.updateNoteContent(uuid, body);
    await refreshCurrentNotes();
    await loadBooks();
  }

  Future<void> moveNote(String uuid, String bookUuid) async {
    await db.moveNote(uuid, bookUuid);
    await refreshCurrentNotes();
    await loadBooks();
  }

  Future<void> deleteNote(String uuid) async {
    await db.removeNoteByUuid(uuid);
    await refreshCurrentNotes();
    await loadBooks();
  }

  Future<Note?> getNote(String uuid) => db.getActiveNote(uuid);

  // ---------------------------------------------------------------------
  // Search
  // ---------------------------------------------------------------------

  Future<void> search(String query, {String? bookLabel}) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      _searchResults = const [];
      notifyListeners();
      return;
    }
    _searchResults = await db.searchNotes(trimmed, bookLabel: bookLabel);
    notifyListeners();
  }

  void clearSearch() {
    _searchResults = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------------
  // Sync
  // ---------------------------------------------------------------------

  Future<SyncResult> sync({
    bool full = false,
    Future<bool> Function(int books, int notes)? confirmUpload,
  }) async {
    if (_syncing) {
      return const SyncResult(
          downloadedBooks: 0,
          downloadedNotes: 0,
          uploadedBooks: 0,
          uploadedNotes: 0);
    }

    _syncing = true;
    _syncError = null;
    notifyListeners();

    try {
      final result = await syncService.sync(
        full: full,
        confirmEmptyServerUpload: confirmUpload,
      );
      final parts = <String>[];
      if (result.uploadedNotes > 0 || result.uploadedBooks > 0) {
        parts.add('uploaded ${result.uploadedNotes} notes');
      }
      if (result.downloadedNotes > 0 || result.downloadedBooks > 0) {
        parts.add('downloaded ${result.downloadedNotes} notes');
      }
      if (result.hasFailures) {
        // A partial sync must not read as a clean one.
        final failed = result.failedUploads;
        _syncError = 'Could not upload ${failed.length} item(s): '
            '${failed.take(3).join(', ')}${failed.length > 3 ? '…' : ''}';
        _lastSyncMessage = parts.isEmpty
            ? 'Sync incomplete: ${failed.length} item(s) not uploaded'
            : 'Synced: ${parts.join(', ')} — '
                '${failed.length} item(s) not uploaded';
      } else {
        _lastSyncMessage = parts.isEmpty
            ? 'Already up to date'
            : 'Synced: ${parts.join(', ')}';
      }
      _lastSyncTime = DateTime.now().toString();
      await loadBooks();
      await refreshCurrentNotes();
      return result;
    } on NotLoggedInException {
      // The server rejected the stored session: drop it locally so the UI
      // stops claiming the user is signed in.
      await sessionProvider.invalidateSession();
      _syncError = 'Session expired, sign in again';
      rethrow;
    } catch (e) {
      if (e is! SyncCancelledException) {
        _syncError = e.toString();
      }
      rethrow;
    } finally {
      _syncing = false;
      notifyListeners();
    }
  }

  void clearSyncError() {
    _syncError = null;
    notifyListeners();
  }
}