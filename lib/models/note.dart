import 'package:flutter/material.dart';

/// A note. Mirrors the `notes` table used by the original Dnote client.
class Note {
  final int rowId;
  final String uuid;
  final String bookUuid;
  final String body;
  final int addedOn;
  final int editedOn;
  final int usn;
  final bool deleted;
  final bool dirty;

  /// Joined label of the book this note belongs to (not always populated).
  final String? bookLabel;

  const Note({
    this.rowId = 0,
    required this.uuid,
    required this.bookUuid,
    required this.body,
    required this.addedOn,
    this.editedOn = 0,
    this.usn = 0,
    this.deleted = false,
    this.dirty = false,
    this.bookLabel,
  });

  Note copyWith({
    int? rowId,
    String? uuid,
    String? bookUuid,
    String? body,
    int? addedOn,
    int? editedOn,
    int? usn,
    bool? deleted,
    bool? dirty,
    String? bookLabel,
  }) {
    return Note(
      rowId: rowId ?? this.rowId,
      uuid: uuid ?? this.uuid,
      bookUuid: bookUuid ?? this.bookUuid,
      body: body ?? this.body,
      addedOn: addedOn ?? this.addedOn,
      editedOn: editedOn ?? this.editedOn,
      usn: usn ?? this.usn,
      deleted: deleted ?? this.deleted,
      dirty: dirty ?? this.dirty,
      bookLabel: bookLabel ?? this.bookLabel,
    );
  }

  /// Builds a note from a SQLite row.
  factory Note.fromRow(Map<String, Object?> row) {
    return Note(
      rowId: (row['rowid'] as int?) ?? (row['row_id'] as int?) ?? 0,
      uuid: row['uuid'] as String,
      bookUuid: row['book_uuid'] as String,
      body: (row['body'] as String?) ?? '',
      addedOn: (row['added_on'] as int?) ?? 0,
      editedOn: (row['edited_on'] as int?) ?? 0,
      usn: (row['usn'] as int?) ?? 0,
      deleted: (row['deleted'] as int? ?? 0) == 1,
      dirty: (row['dirty'] as int? ?? 0) == 1,
      bookLabel: row['book_label'] as String?,
    );
  }

  Map<String, Object?> toRow() {
    return {
      'uuid': uuid,
      'book_uuid': bookUuid,
      'body': body,
      'added_on': addedOn,
      'edited_on': editedOn,
      'usn': usn,
      'deleted': deleted ? 1 : 0,
      'dirty': dirty ? 1 : 0,
    };
  }

  DateTime get addedAt => DateTime.fromMicrosecondsSinceEpoch(addedOn ~/ 1000);
  DateTime get editedAt => DateTime.fromMicrosecondsSinceEpoch(editedOn ~/ 1000);

  /// True if the note has been edited after creation.
  bool get isEdited => editedOn > 0 && editedOn != addedOn;

  /// First non-empty line of the body, used as a preview.
  String get preview {
    final lines = body.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);
    return lines.isEmpty ? '' : lines.first;
  }

  /// True if the body carries conflict markers produced during sync.
  bool get hasConflictMarkers =>
      body.contains('<<<<<<<') || body.contains('>>>>>>>');
}

/// A search hit from the FTS index.
class SearchResult {
  final int rowId;
  final String bookLabel;
  final String snippet;

  const SearchResult({
    required this.rowId,
    required this.bookLabel,
    required this.snippet,
  });

  /// Renders the `<dnotehl>`/`</dnotehl>`-wrapped snippet into colored spans.
  List<InlineSpan> toSpans(Color highlightColor, TextStyle base) {
    final spans = <InlineSpan>[];
    var cursor = 0;
    const beginTag = '<dnotehl>';
    const endTag = '</dnotehl>';
    while (cursor < snippet.length) {
      final begin = snippet.indexOf(beginTag, cursor);
      if (begin == -1) {
        spans.add(TextSpan(text: snippet.substring(cursor), style: base));
        break;
      }
      if (begin > cursor) {
        spans.add(TextSpan(text: snippet.substring(cursor, begin), style: base));
      }
      final contentStart = begin + beginTag.length;
      final end = snippet.indexOf(endTag, contentStart);
      if (end == -1) {
        spans.add(TextSpan(text: snippet.substring(contentStart), style: base));
        break;
      }
      spans.add(TextSpan(
        text: snippet.substring(contentStart, end),
        style: base.copyWith(
          color: highlightColor,
          fontWeight: FontWeight.bold,
        ),
      ));
      cursor = end + endTag.length;
    }
    return spans;
  }
}