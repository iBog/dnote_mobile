import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/book.dart';
import '../providers/notes_provider.dart';
import '../providers/session_provider.dart';
import '../services/sync_service.dart';
import '../utils/book_name_validator.dart';
import '../widgets/add_note_sheet.dart';
import '../widgets/book_tile.dart';
import '../widgets/fab_menu.dart';

/// Main screen: lists all books, exposes search, settings and sync.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  @override
  Widget build(BuildContext context) {
    final notes = context.watch<NotesProvider>();
    final session = context.watch<SessionProvider>();
    final scheme = Theme.of(context).colorScheme;

    return Stack(
      children: [
        Scaffold(
          appBar: AppBar(
            title: const Text('Dnote'),
            actions: [
              IconButton(
                tooltip: 'Search',
                icon: const Icon(Icons.search),
                onPressed: () => context.push('/search'),
              ),
              if (notes.syncing)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: Center(
                    child: SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2.5),
                    ),
                  ),
                )
              else
                IconButton(
                  tooltip: 'Sync',
                  icon: const Icon(Icons.sync),
                  onPressed: () => _sync(),
                ),
              IconButton(
                tooltip: 'Settings',
                icon: const Icon(Icons.settings_outlined),
                onPressed: () => context.push('/settings'),
              ),
            ],
          ),
          body: Column(
            children: [
              if (!session.isAuthenticated && !session.signInPromptDismissed)
                Material(
                  color: scheme.secondaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.only(
                      left: 16,
                      right: 4,
                      top: 8,
                      bottom: 8,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            'Sign in to sync your notes with a Dnote server. '
                            'You can keep using Dnote locally without an account.',
                            style: TextStyle(
                              color: scheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                        TextButton(
                          onPressed: () => context.push('/login'),
                          child: const Text('Sign in'),
                        ),
                        IconButton(
                          tooltip: 'Dismiss',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.close, size: 20),
                          color: scheme.onSecondaryContainer,
                          onPressed: () =>
                              context.read<SessionProvider>()
                                  .dismissSignInPrompt(),
                        ),
                      ],
                    ),
                  ),
                ),
              if (notes.syncing) const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => _sync(),
                  child: notes.books.isEmpty
                      ? _EmptyState(onAdd: _addNote, syncing: notes.syncing)
                      : ListView.separated(
                          physics: const AlwaysScrollableScrollPhysics(),
                          itemCount: notes.books.length,
                          separatorBuilder: (_, _) => const Divider(
                            height: 1,
                            indent: 16,
                            endIndent: 16,
                          ),
                          itemBuilder: (context, index) {
                            final book = notes.books[index];
                            return BookTile(
                              book: book,
                              onTap: () => context.push('/book/${book.uuid}'),
                              onLongPress: () => _showBookMenu(book),
                            );
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
        Positioned.fill(
          child: FabMenu(
            entries: [
              FabMenuEntry(
                label: 'New book',
                icon: Icons.create_new_folder_outlined,
                onPressed: _addBook,
              ),
              FabMenuEntry(
                label: 'New note',
                icon: Icons.note_add_outlined,
                onPressed: _addNote,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _sync() async {
    final notes = context.read<NotesProvider>();
    final messenger = ScaffoldMessenger.of(context);
    try {
      await notes.sync(
        confirmUpload: (books, count) => _confirmEmptyServer(books, count),
      );
      messenger.showSnackBar(
        SnackBar(content: Text(notes.lastSyncMessage ?? 'Synced')),
      );
    } on NotLoggedInException {
      if (!mounted) return;
      messenger.showSnackBar(
        const SnackBar(content: Text('Sign in to sync your notes')),
      );
      context.push('/login');
    } on SyncCancelledException {
      // User declined to upload local data to an empty server.
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('Sync failed: ${e.toString()}')),
      );
    }
  }

  Future<bool> _confirmEmptyServer(int books, int notes) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Upload local notes?'),
        content: Text(
          'The server is empty but you have $books book(s) and $notes '
          'note(s) locally. Upload them to the server?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Upload'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _addNote() async {
    final notes = context.read<NotesProvider>();
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => AddNoteSheet(
        books: notes.books,
        onSubmit: (book, body) => notes.addNote(book, body),
      ),
    );
  }

  Future<void> _addBook() async {
    final notes = context.read<NotesProvider>();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => const _TextPromptDialog(
        title: 'New book',
        hintText: 'Book name',
        helperText: 'No spaces allowed',
        confirmLabel: 'Create',
      ),
    );
    if (name == null || name.isEmpty) return;
    final error = validateBookName(name);
    if (error != null) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    await notes.createBook(name);
  }

  Future<void> _showBookMenu(Book book) async {
    final action = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('${book.label}  (${book.noteCount ?? 0} notes)'),
              dense: true,
            ),
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Rename book'),
              onTap: () => Navigator.pop(ctx, 'rename'),
            ),
            ListTile(
              leading: const Icon(Icons.delete_outline),
              title: const Text('Delete book'),
              onTap: () => Navigator.pop(ctx, 'delete'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    if (action == 'rename') {
      await _renameBook(book);
    } else if (action == 'delete') {
      await _deleteBook(book);
    }
  }

  Future<void> _renameBook(Book book) async {
    final notes = context.read<NotesProvider>();
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => _TextPromptDialog(
        title: 'Rename book',
        hintText: 'Book name',
        initialValue: book.label,
        confirmLabel: 'Save',
      ),
    );
    if (newName == null || newName.isEmpty || newName == book.label) return;
    await notes.renameBook(book.uuid, newName);
  }

  Future<void> _deleteBook(Book book) async {
    final notes = context.read<NotesProvider>();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete "${book.label}"?'),
        content: const Text(
          'This will delete the book and all of its notes. The change is '
          'synced to the server on the next sync.',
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
    if (confirmed == true) {
      await notes.deleteBook(book.label);
    }
  }
}

/// Single-field prompt dialog used for creating and renaming books.
///
/// The controller belongs to the dialog's own state rather than the caller:
/// disposing it right after `showDialog` returns races with the route's exit
/// animation, which rebuilds the field one last time and then trips on a
/// disposed controller.
class _TextPromptDialog extends StatefulWidget {
  final String title;
  final String hintText;
  final String confirmLabel;
  final String? helperText;
  final String? initialValue;

  const _TextPromptDialog({
    required this.title,
    required this.hintText,
    required this.confirmLabel,
    this.helperText,
    this.initialValue,
  });

  @override
  State<_TextPromptDialog> createState() => _TextPromptDialogState();
}

class _TextPromptDialogState extends State<_TextPromptDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialValue);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.pop(context, _controller.text.trim());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        decoration: InputDecoration(
          hintText: widget.hintText,
          helperText: widget.helperText,
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(widget.confirmLabel),
        ),
      ],
    );
  }
}

class _EmptyState extends StatelessWidget {
  final VoidCallback onAdd;
  final bool syncing;

  const _EmptyState({required this.onAdd, required this.syncing});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return LayoutBuilder(
      builder: (context, constraints) => ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          SizedBox(height: constraints.maxHeight * 0.25),
          Icon(Icons.menu_book_outlined, size: 64, color: scheme.outline),
          const SizedBox(height: 16),
          Center(
            child: Text(
              'No books yet',
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              syncing
                  ? 'Syncing…'
                  : 'Tap "New note" to create your first note.',
              style: TextStyle(color: scheme.onSurfaceVariant),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}
