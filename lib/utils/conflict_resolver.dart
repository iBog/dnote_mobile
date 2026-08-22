import 'package:diff_match_patch/diff_match_patch.dart';

/// Conflict marker labels - identical to the original Dnote client.
const conflictLabelLocal = '<<<<<<< Local\n';
const conflictLabelServer = '>>>>>>> Server\n';
const conflictLabelDivide = '=======\n';

String _sanitize(String s) => s.endsWith('\n') ? s : '$s\n';

/// Builds a conflict report between the local and the server copy of a note
/// body, using a line-level diff. Port of `reportBodyConflict` from the
/// original client (`pkg/cli/cmd/sync/merge.go`).
String reportBodyConflict(String localBody, String remoteBody) {
  final dmp = DiffMatchPatch()..diffTimeout = double.infinity;
  final diffs = dmp.diff(localBody, remoteBody, true);

  const modeNormal = 0;
  const modeLocal = 1;
  const modeRemote = 2;

  var mode = modeNormal;
  final ret = StringBuffer();
  final maxIdx = diffs.length - 1;

  for (var idx = 0; idx < diffs.length; idx++) {
    final d = diffs[idx];

    if (d.operation == DIFF_EQUAL) {
      if (mode != modeNormal) {
        mode = modeNormal;
        ret.write(conflictLabelServer);
      }
      ret.write(d.text);
    }

    final sanitized = _sanitize(d.text);

    if (d.operation == DIFF_DELETE) {
      if (mode == modeNormal) {
        mode = modeLocal;
        ret.write(conflictLabelLocal);
      }
      ret.write(sanitized);
    }

    if (d.operation == DIFF_INSERT) {
      if (mode == modeLocal) {
        mode = modeRemote;
        ret.write(conflictLabelDivide);
      }
      ret.write(sanitized);

      if (idx == maxIdx) {
        ret.write(conflictLabelServer);
      }
    }
  }

  return ret.toString();
}

/// Prepends a "moved to a different book" conflict report to [body].
/// Port of `reportBookConflict` from the original client.
String reportBookConflict(
  String body,
  String localBookName,
  String serverBookName,
) {
  final builder = StringBuffer()
    ..write(conflictLabelLocal)
    ..write('Moved to the book $localBookName\n')
    ..write(conflictLabelDivide)
    ..write('Moved to the book $serverBookName\n')
    ..write(conflictLabelServer)
    ..write('\n')
    ..write(body);
  return builder.toString();
}