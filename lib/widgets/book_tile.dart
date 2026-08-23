import 'package:flutter/material.dart';

import '../models/book.dart';

/// List tile for a book with its note count.
class BookTile extends StatelessWidget {
  final Book book;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const BookTile({
    super.key,
    required this.book,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final count = book.noteCount ?? 0;
    return ListTile(
      dense: true,
      leading: CircleAvatar(
        backgroundColor: scheme.secondaryContainer,
        foregroundColor: scheme.onSecondaryContainer,
        child: const Icon(Icons.menu_book_outlined),
      ),
      title: Text(book.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(count == 1 ? '1 note' : '$count notes'),
      trailing: const Icon(Icons.chevron_right),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}