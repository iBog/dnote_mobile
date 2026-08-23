import 'package:flutter/material.dart';

import '../models/note.dart';
import '../utils/date_utils.dart';
import '../utils/markdown_inline.dart';

/// List tile for a note: first line preview + last modified date.
class NoteTile extends StatelessWidget {
  final Note note;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;

  const NoteTile({
    super.key,
    required this.note,
    required this.onTap,
    this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final preview = note.preview;
    final ts = note.editedOn > 0 ? note.editedOn : note.addedOn;
    final date = formatNoteDate(ts);

    return ListTile(
      dense: true,
      leading: note.hasConflictMarkers
          ? Icon(Icons.warning_amber_rounded, color: scheme.error)
          : Icon(Icons.note_outlined, color: scheme.onSurfaceVariant),
      title: preview.isEmpty
          ? Text(
              'Empty note',
              style: TextStyle(color: scheme.outline, fontStyle: FontStyle.italic),
            )
          : Text.rich(
              TextSpan(
                children: markdownInlineSpans(preview, linkColor: scheme.primary),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
      subtitle: Text(
        date.isEmpty ? '' : note.isEdited ? 'Edited $date' : date,
      ),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}