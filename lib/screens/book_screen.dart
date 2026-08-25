import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../models/note.dart';
import '../providers/notes_provider.dart';
import '../widgets/add_note_sheet.dart';
import '../widgets/note_tile.dart';

/// Shows the notes inside a single book.
class BookScreen extends StatefulWidget {
  final String uuid;

  const BookScreen({super.key, required this.uuid});

  @override
  State<BookScreen> createState() => _BookScreenState();
}

class _BookScreenState extends State<BookScreen> {
  @override
  void initState() {
    super.initState();
    context.read<NotesProvider>().openBook(widget.uuid);
  }

  @override
  Widget build(BuildContext context) {
    final notes = context.watch<NotesProvider>();
    final book = notes.currentBook;
    final scheme = Theme.of(context).colorScheme;
    // `currentBook` and `notes` are provider-wide, so they can still describe
    // the previously opened book on the first frame. Only trust them once
    // they refer to this screen's book.
    final isCurrent = book != null && book.uuid == widget.uuid;
    final isEmptyBook = isCurrent && notes.notes.isEmpty;

    return Scaffold(
      appBar: AppBar(
        title: Text(book?.label ?? 'Book'),
        actions: [
          // Nothing to search through in an empty book.
          if (isCurrent && !isEmptyBook)
            IconButton(
              tooltip: 'Search in this book',
              icon: const Icon(Icons.search),
              onPressed: () => context.push('/search', extra: book.label),
            ),
          if (isEmptyBook)
            IconButton(
              tooltip: 'Delete book',
              icon: const Icon(Icons.delete_outline),
              onPressed: () => _deleteBook(book),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => notes.openBook(widget.uuid),
        child: notes.notes.isEmpty
            ? ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const SizedBox(height: 200),
                  Icon(Icons.notes, size: 64, color: scheme.outline),
                  const SizedBox(height: 16),
                  Center(
                    child: Text(
                      'No notes in this book',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Center(
                    child: Text(
                      'Tap "New note" to add one.',
                      style: TextStyle(color: scheme.onSurfaceVariant),
                    ),
                  ),
                ],
              )
            : ListView.builder(
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: notes.notes.length,
                itemBuilder: (context, index) {
                  final note = notes.notes[index];
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      NoteTile(
                        note: note,
                        onTap: () => context.push('/note/${note.uuid}'),
                        onLongPress: () => _showNoteMenu(note),
                      ),
                      if (index < notes.notes.length - 1)
                        const Divider(height: 1, indent: 16, endIndent: 16),
                    ],
                  );
                },
              ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addNote(book?.label),
        icon: const Icon(Icons.add),
        label: const Text('New note'),
      ),
    );
  }

  Future<void> _addNote(String? bookLabel) async {
    final notes = context.read<NotesProvider>();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AddNoteSheet(
        books: notes.books,
        initialBook: bookLabel,
        onSubmit: (book, body) => notes.addNote(book, body),
      ),
    );
  }

  /// Deletes the open book. Only offered while it holds no notes, so this
  /// cannot take content down with it.
  Future<void> _deleteBook(Book book) async {
    final notes = context.read<NotesProvider>();
    final router = GoRouter.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${book.label}"?'),
        content: const Text(
          'The book is empty. It is removed locally and on the server on '
          'the next sync.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    await notes.deleteBook(book.label);
    router.pop();
  }

  Future<void> _showNoteMenu(Note note) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(note.preview.isEmpty ? 'Note' : note.preview,
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              dense: true,
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.open_in_new),
              title: const Text('Open note'),
              onTap: () => Navigator.pop(ctx, 'open'),
            ),
            ListTile(
              leading: const Icon(Icons.drive_file_move_outline),
              title: const Text('Move to another book'),
              onTap: () => Navigator.pop(ctx, 'move'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete note'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;

    switch (action) {
      case 'open':
        context.push('/note/${note.uuid}');
      case 'move':
        await _moveNote(note);
      case 'delete':
        await _deleteNote(note);
    }
  }

  Future<void> _moveNote(Note note) async {
    final notes = context.read<NotesProvider>();
    final targetUuid = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Move to another book'),
        children: [
          for (final book in notes.books)
            if (book.uuid != note.bookUuid)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, book.uuid),
                child: Text(book.label),
              ),
        ],
      ),
    );
    if (targetUuid == null || !mounted) return;
    await notes.moveNote(note.uuid, targetUuid);
  }

  Future<void> _deleteNote(Note note) async {
    final notes = context.read<NotesProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this note?'),
        content: const Text(
            'The note is removed locally and on the server on the next sync.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
            ),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await notes.deleteNote(note.uuid);
    }
  }
}