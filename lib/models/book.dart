/// A book (folder) that holds notes.
///
/// Mirrors the `books` table used by the original Dnote client.
class Book {
  final String uuid;
  final String label;
  final int usn;
  final bool deleted;
  final bool dirty;

  /// Number of active (non-deleted) notes, populated by the list query.
  final int? noteCount;

  const Book({
    required this.uuid,
    required this.label,
    this.usn = 0,
    this.deleted = false,
    this.dirty = false,
    this.noteCount,
  });

  Book copyWith({
    String? uuid,
    String? label,
    int? usn,
    bool? deleted,
    bool? dirty,
    int? noteCount,
  }) {
    return Book(
      uuid: uuid ?? this.uuid,
      label: label ?? this.label,
      usn: usn ?? this.usn,
      deleted: deleted ?? this.deleted,
      dirty: dirty ?? this.dirty,
      noteCount: noteCount ?? this.noteCount,
    );
  }

  /// Builds a book from a SQLite row.
  factory Book.fromRow(Map<String, Object?> row) {
    return Book(
      uuid: row['uuid'] as String,
      label: row['label'] as String,
      usn: (row['usn'] as int?) ?? 0,
      deleted: (row['deleted'] as int? ?? 0) == 1,
      dirty: (row['dirty'] as int? ?? 0) == 1,
      noteCount: row['note_count'] as int?,
    );
  }

  /// Builds a book from the server `book` object (CreateBook / UpdateBook).
  factory Book.fromServerJson(Map<String, dynamic> json) {
    return Book(
      uuid: json['uuid'] as String,
      label: json['label'] as String,
      usn: (json['usn'] as num?)?.toInt() ?? 0,
    );
  }
}