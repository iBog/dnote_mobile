final _numericReg = RegExp(r'^\d+$');
const _reservedNames = ['trash', 'conflicts'];

/// Validates a book name the same way the original Dnote client does.
/// Returns an error message, or null when the name is valid.
String? validateBookName(String name) {
  if (name.isEmpty) return 'The book name is empty';
  if (_reservedNames.contains(name)) return 'The book name is reserved';
  if (_numericReg.hasMatch(name)) {
    return 'The book name cannot contain only numbers';
  }
  if (name.contains(' ')) return 'The book name cannot contain spaces';
  if (name.contains('\n') || name.contains('\r\n')) {
    return 'The book name contains multiple lines';
  }
  return null;
}