# Dnote Mobile

Local-first notes app for mobile and desktop, compatible with the
[Dnote](https://www.getdnote.com) server and client.

Dnote Mobile keeps notes in a local SQLite database and optionally syncs them
with a Dnote server (self-hosted or `api.getdnote.com`) using the v3 API.

## Screenshots

<table>
  <tr>
    <td align="center"><img src="docs/2_book_notes.png" alt="Books list" width="200"></td>
    <td align="center"><img src="docs/1_main_page.png" alt="Notes in a book" width="200"></td>
    <td align="center"><img src="docs/3_note_edit.png" alt="Note editor" width="200"></td>
    <td align="center"><img src="docs/4_note_md_preview.png" alt="Markdown preview" width="200"></td>
  </tr>
  <tr>
    <td align="center">Books</td>
    <td align="center">Notes in a book</td>
    <td align="center">Note Editor</td>
    <td align="center">Note in MD preview</td>
  </tr>
</table>

## Features

- Create, edit, move and delete notes and books
- Full-text search (FTS5) with highlighted snippets
- Incremental and full sync with conflict resolution
- Works fully offline; syncing only requires a Dnote account

## Requirements

- Flutter SDK (Dart `^3.13.0`)

## Getting started

```bash
flutter pub get
flutter run
```

## Sync

Open **Settings → API endpoint** (or the **Sign in** screen) and enter the
server URL — just the root, e.g. `http://192.168.2.81:3001`. The client appends
`/api` automatically. Then sign in with your Dnote account.

## Testing

```bash
flutter test
```

## Code quality

```bash
dart format .
dart analyze
```

## Release build (Android)

Signing requires a keystore. Create `android/key.properties`:

```properties
storePassword=<store password>
keyPassword=<key password>
keyAlias=upload
storeFile=upload-keystore.jks
```

and place `upload-keystore.jks` in `android/app/`. Both files are gitignored —
back them up; losing them means you can't update an already-published app.

Then build:

```bash
flutter build apk --release --build-number=831 --target-platform android-arm,android-arm64
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.
