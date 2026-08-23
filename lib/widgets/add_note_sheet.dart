import 'package:flutter/material.dart';

import '../models/book.dart';
import '../utils/book_name_validator.dart';

/// Bottom sheet to create a new note: pick a book from a searchable dropdown
/// or add a new one, then write the note content.
class AddNoteSheet extends StatefulWidget {
  final List<Book> books;
  final String? initialBook;
  final Future<void> Function(String bookLabel, String body) onSubmit;

  const AddNoteSheet({
    super.key,
    required this.books,
    this.initialBook,
    required this.onSubmit,
  });

  @override
  State<AddNoteSheet> createState() => _AddNoteSheetState();
}

class _AddNoteSheetState extends State<AddNoteSheet> {
  static const _newBookOption = '__new_book__';

  String? _selectedBook;
  bool _creatingNew = false;

  final _menuController = TextEditingController();
  final _newBookController = TextEditingController();
  final _newBookFocus = FocusNode();
  final _contentController = TextEditingController();
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialBook;
    if (initial != null && initial.isNotEmpty) {
      final exists = widget.books
          .any((b) => b.label.toLowerCase() == initial.toLowerCase());
      if (exists) {
        _selectedBook = widget.books
            .firstWhere((b) => b.label.toLowerCase() == initial.toLowerCase())
            .label;
        _menuController.text = _selectedBook!;
      } else {
        _creatingNew = true;
        _newBookController.text = initial;
      }
    }
  }

  @override
  void dispose() {
    _menuController.dispose();
    _newBookController.dispose();
    _newBookFocus.dispose();
    _contentController.dispose();
    super.dispose();
  }

  void _onSelected(String? value) {
    if (value == null) return;
    if (value == _newBookOption) {
      setState(() {
        _creatingNew = true;
        _selectedBook = null;
        _error = null;
      });
      _menuController.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _newBookFocus.requestFocus();
      });
    } else {
      setState(() {
        _selectedBook = value;
        _creatingNew = false;
        _error = null;
      });
    }
  }

  String? get _bookName {
    if (_creatingNew) return _newBookController.text.trim();
    return _selectedBook;
  }

  Future<void> _submit() async {
    final bookName = _bookName;
    final body = _contentController.text;

    if (bookName == null || bookName.isEmpty) {
      setState(() => _error = 'Select a book or add a new one');
      return;
    }
    final nameError = validateBookName(bookName);
    if (nameError != null) {
      setState(() => _error = nameError);
      return;
    }
    if (body.trim().isEmpty) {
      setState(() => _error = 'The note content is empty');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      await widget.onSubmit(bookName, body);
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final labels = widget.books
        .map((b) => b.label)
        .toSet()
        .toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return Padding(
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('New note', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            DropdownMenu<String>(
              controller: _menuController,
              width: double.infinity,
              expandedInsets: EdgeInsets.zero,
              enableSearch: true,
              enableFilter: true,
              requestFocusOnTap: true,
              label: const Text('Book'),
              hintText: 'Select a book',
              menuStyle: const MenuStyle(
                visualDensity: VisualDensity.compact,
              ),
              onSelected: _onSelected,
              filterCallback: (entries, filter) {
                final query = filter.toLowerCase();
                return [
                  const DropdownMenuEntry(
                      value: _newBookOption, label: '+ New book…'),
                  ...entries.where((e) =>
                      e.value != _newBookOption &&
                      e.label.toLowerCase().contains(query)),
                ];
              },
              dropdownMenuEntries: [
                const DropdownMenuEntry(
                    value: _newBookOption, label: '+ New book…'),
                for (final label in labels)
                  DropdownMenuEntry(value: label, label: label),
              ],
            ),
            if (_creatingNew) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _newBookController,
                focusNode: _newBookFocus,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(
                  labelText: 'New book name',
                  helperText: 'No spaces allowed',
                ),
                textInputAction: TextInputAction.next,
              ),
            ],
            const SizedBox(height: 16),
            TextField(
              controller: _contentController,
              decoration: const InputDecoration(
                labelText: 'Note content',
                alignLabelWithHint: true,
              ),
              minLines: 4,
              maxLines: 8,
              autofocus: true,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: scheme.error),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: _submitting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.add),
              label: const Text('Add note'),
            ),
          ],
        ),
      ),
    );
  }
}