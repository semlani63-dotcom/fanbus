String asciiDigits(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  const persian = '۰۱۲۳۴۵۶۷۸۹';
  return input.split('').map((char) {
    final first = arabic.indexOf(char);
    if (first >= 0) return first.toString();
    final second = persian.indexOf(char);
    return second >= 0 ? second.toString() : char;
  }).join();
}

String? normalizedPhone(String input) {
  var value = asciiDigits(input).replaceAll(RegExp(r'[\s()-]'), '');
  if (RegExp(r'^0[567][0-9]{8}$').hasMatch(value)) {
    value = '+213${value.substring(1)}';
  }
  if (!RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(value)) return null;
  return value;
}

String? normalizedOtp(String input) {
  final value = asciiDigits(input).replaceAll(RegExp(r'\s'), '');
  return RegExp(r'^[0-9]{6,10}$').hasMatch(value) ? value : null;
}
