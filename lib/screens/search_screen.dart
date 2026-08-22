import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/notes_provider.dart';

/// Full-text search over all notes (FTS5), with highlighted snippets.
class SearchScreen extends StatefulWidget {
  final String? bookLabel;

  const SearchScreen({super.key, this.bookLabel});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String? _bookLabel;

  @override
  void initState() {
    super.initState();
    _bookLabel = widget.bookLabel;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    setState(() {});
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        context.read<NotesProvider>().search(value, bookLabel: _bookLabel);
      }
    });
  }

  void _clear() {
    _debounce?.cancel();
    _controller.clear();
    context.read<NotesProvider>().clearSearch();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final notes = context.watch<NotesProvider>();
    final results = notes.searchResults;
    final scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          autofocus: true,
          onChanged: _onChanged,
          decoration: InputDecoration(
            hintText: _bookLabel == null
                ? 'Search notes…'
                : 'Search in $_bookLabel…',
            border: InputBorder.none,
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Clear search',
                    icon: const Icon(Icons.close),
                    onPressed: _clear,
                  ),
          ),
        ),
        actions: [
          if (_bookLabel != null)
            IconButton(
              tooltip: 'Clear book filter',
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(() => _bookLabel = null);
                context.read<NotesProvider>().search(
                      _controller.text,
                      bookLabel: null,
                    );
              },
            ),
        ],
      ),
      body: results == null
          ? Center(
              child: Text(
                'Type to search across all notes.',
                style: TextStyle(color: scheme.onSurfaceVariant),
              ),
            )
          : results.isEmpty
              ? Center(
                  child: Text(
                    'No notes found.',
                    style: TextStyle(color: scheme.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  itemCount: results.length,
                  separatorBuilder: (_, _) =>
                      const Divider(height: 1, indent: 16, endIndent: 16),
                  itemBuilder: (context, index) {
                    final result = results[index];
                    return ListTile(
                      leading: Icon(Icons.search, color: scheme.onSurfaceVariant),
                      title: Text.rich(
                        TextSpan(
                          children: result.toSpans(
                            scheme.primary,
                            const TextStyle(fontSize: 15),
                          ),
                        ),
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(result.bookLabel),
                      onTap: () => context.push('/note/${result.rowId}'),
                    );
                  },
                ),
    );
  }
}