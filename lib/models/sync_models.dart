// Sync-related models matching the Dnote server's `/v3/sync/*` responses.

/// Response of `GET /v3/sync/state`.
class SyncState {
  final int fullSyncBefore;
  final int maxUsn;
  final int currentTime;

  const SyncState({
    required this.fullSyncBefore,
    required this.maxUsn,
    required this.currentTime,
  });

  factory SyncState.fromJson(Map<String, dynamic> json) {
    return SyncState(
      fullSyncBefore: (json['full_sync_before'] as num?)?.toInt() ?? 0,
      maxUsn: (json['max_usn'] as num?)?.toInt() ?? 0,
      currentTime: (json['current_time'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A note as delivered inside a sync fragment.
class SyncFragmentNote {
  final String uuid;
  final String bookUuid;
  final int usn;
  final int addedOn;
  final int editedOn;
  final String body;
  final bool deleted;

  const SyncFragmentNote({
    required this.uuid,
    required this.bookUuid,
    required this.usn,
    required this.addedOn,
    required this.editedOn,
    required this.body,
    required this.deleted,
  });

  factory SyncFragmentNote.fromJson(Map<String, dynamic> json) {
    return SyncFragmentNote(
      uuid: json['uuid'] as String,
      bookUuid: json['book_uuid'] as String,
      usn: (json['usn'] as num?)?.toInt() ?? 0,
      addedOn: (json['added_on'] as num?)?.toInt() ?? 0,
      editedOn: (json['edited_on'] as num?)?.toInt() ?? 0,
      body: (json['content'] as String?) ?? '',
      deleted: json['deleted'] as bool? ?? false,
    );
  }
}

/// A book as delivered inside a sync fragment.
class SyncFragmentBook {
  final String uuid;
  final int usn;
  final int addedOn;
  final String label;
  final bool deleted;

  const SyncFragmentBook({
    required this.uuid,
    required this.usn,
    required this.addedOn,
    required this.label,
    required this.deleted,
  });

  factory SyncFragmentBook.fromJson(Map<String, dynamic> json) {
    return SyncFragmentBook(
      uuid: json['uuid'] as String,
      usn: (json['usn'] as num?)?.toInt() ?? 0,
      addedOn: (json['added_on'] as num?)?.toInt() ?? 0,
      label: (json['label'] as String?) ?? '',
      deleted: json['deleted'] as bool? ?? false,
    );
  }
}

/// A piece of the server's state, from `GET /v3/sync/fragment`.
class SyncFragment {
  final int fragMaxUsn;
  final int userMaxUsn;
  final int currentTime;
  final List<SyncFragmentNote> notes;
  final List<SyncFragmentBook> books;
  final List<String> expungedNotes;
  final List<String> expungedBooks;

  const SyncFragment({
    required this.fragMaxUsn,
    required this.userMaxUsn,
    required this.currentTime,
    required this.notes,
    required this.books,
    required this.expungedNotes,
    required this.expungedBooks,
  });

  factory SyncFragment.fromJson(Map<String, dynamic> json) {
    final fragment = json['fragment'] is Map<String, dynamic>
        ? json['fragment'] as Map<String, dynamic>
        : json;
    return SyncFragment(
      fragMaxUsn: (fragment['frag_max_usn'] as num?)?.toInt() ?? 0,
      userMaxUsn: (fragment['user_max_usn'] as num?)?.toInt() ?? 0,
      currentTime: (fragment['current_time'] as num?)?.toInt() ?? 0,
      notes: (fragment['notes'] as List<dynamic>? ?? [])
          .map((e) => SyncFragmentNote.fromJson(e as Map<String, dynamic>))
          .toList(),
      books: (fragment['books'] as List<dynamic>? ?? [])
          .map((e) => SyncFragmentBook.fromJson(e as Map<String, dynamic>))
          .toList(),
      expungedNotes:
          (fragment['expunged_notes'] as List<dynamic>? ?? []).cast<String>(),
      expungedBooks:
          (fragment['expunged_books'] as List<dynamic>? ?? []).cast<String>(),
    );
  }
}

/// Response of `POST /v3/signin`.
class SigninResponse {
  final String key;
  final int expiresAt;

  const SigninResponse({required this.key, required this.expiresAt});

  factory SigninResponse.fromJson(Map<String, dynamic> json) {
    return SigninResponse(
      key: json['key'] as String,
      expiresAt: (json['expires_at'] as num?)?.toInt() ?? 0,
    );
  }
}