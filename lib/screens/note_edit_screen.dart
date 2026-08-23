import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../models/note.dart';
import '../providers/notes_provider.dart';

/// View / edit a single note.
class NoteEditScreen extends StatefulWidget {
  final int rowId;

  const NoteEditScreen({super.key, required this.rowId});

  @override
  State<NoteEditScreen> createState() => _NoteEditScreenState();
}

class _NoteEditScreenState extends State<NoteEditScreen> {
  final _controller = TextEditingController();
  Note? _note;
  bool _loaded = false;
  bool _dirty = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
    _controller.addListener(() {
      final next = _note != null && _controller.text != _note!.body;
      if (next != _dirty) setState(() => _dirty = next);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final note = await context.read<NotesProvider>().getNote(widget.rowId);
    if (!mounted) return;
    setState(() {
      _note = note;
      _loaded = true;
      _controller.text = note?.body ?? '';
    });
  }

  Future<void> _save() async {
    if (_saving || _note == null) return;
    setState(() => _saving = true);
    try {
      await context.read<NotesProvider>().updateNote(widget.rowId, _controller.text);
      if (mounted) context.pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Failed to save: $e')));
      }
    }
  }

  Future<void> _move() async {
    final notes = context.read<NotesProvider>();
    final targetUuid = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Move to another book'),
        children: [
          for (final book in notes.books)
            if (book.uuid != _note?.bookUuid)
              SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, book.uuid),
                child: Text(book.label),
              ),
        ],
      ),
    );
    if (targetUuid == null || !mounted) return;
    await notes.moveNote(widget.rowId, targetUuid);
    await _load();
  }

  Future<void> _delete() async {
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
      await notes.deleteNote(_note!.uuid);
      if (mounted) context.pop();
    }
  }

  Future<void> _preview() async {
    final body = _controller.text;
    await showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close preview',
      pageBuilder: (context, _, _) => Scaffold(
        appBar: AppBar(
          title: const Text('Preview'),
          actions: [
            IconButton(
              tooltip: 'Close',
              icon: const Icon(Icons.close),
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: MarkdownBody(
            data: body.trim().isEmpty ? '*(empty note)*' : body,
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final note = _note;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(note?.bookLabel ?? 'Note'),
        actions: [
          IconButton(
            tooltip: 'Preview',
            icon: const Icon(Icons.visibility_outlined),
            onPressed: _preview,
          ),
          IconButton(
            tooltip: 'Move to another book',
            icon: const Icon(Icons.drive_file_move_outline),
            onPressed: _move,
          ),
          IconButton(
            tooltip: 'Delete note',
            icon: const Icon(Icons.delete_outline),
            onPressed: _delete,
          ),
          IconButton(
            tooltip: 'Save',
            icon: _saving
                ? const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2.5),
                  )
                : const Icon(Icons.check),
            onPressed: _dirty && !_saving ? _save : null,
          ),
        ],
      ),
      body: Column(
        children: [
          if (note != null && note.hasConflictMarkers)
            Material(
              color: scheme.errorContainer,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(
                  children: [
                    Icon(Icons.warning_amber_rounded,
                        color: scheme.onErrorContainer),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'This note contains sync conflict markers. Edit it to '
                        'keep the version you want.',
                        style: TextStyle(color: scheme.onErrorContainer),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Expanded(
            child: _loaded
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: TextField(
                      controller: _controller,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      keyboardType: TextInputType.multiline,
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        hintText: 'Write your note…',
                      ),
                    ),
                  )
                : const Center(child: CircularProgressIndicator()),
          ),
        ],
      ),
    );
  }
}