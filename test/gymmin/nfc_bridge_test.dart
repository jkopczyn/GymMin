import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  final source = File('android/app/src/main/kotlin/com/gymmane/app/NfcBridge.kt').readAsStringSync();

  test('the NFC bridge reaches the adapter only through its permission check', () {
    expect(RegExp(r'NfcAdapter\.getDefaultAdapter\(').allMatches(source), hasLength(1));
    expect(source, contains('android.Manifest.permission.NFC'));
  });
}
