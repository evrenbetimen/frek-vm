import 'package:flutter_test/flutter_test.dart';
import 'package:peervps/core/tail.dart';

void main() {
  test('nothing new is an empty suffix', () {
    expect(consoleSuffix('boot\nlogin:', 'boot\nlogin:'), '');
  });

  test('appending returns only the new bytes', () {
    expect(consoleSuffix('boot\n', 'boot\nlogin: '), 'login: ');
  });

  test('a slid tail is appended from its overlap', () {
    const shown = 'line one\nline two\nline three\n';
    const next = 'line two\nline three\nline four\n';
    expect(consoleSuffix(shown, next), 'line four\n');
  });

  test('no overlap means the caller redraws', () {
    expect(consoleSuffix('alpha beta', 'gamma delta'), isNull);
  });

  test('empty history shows everything', () {
    expect(consoleSuffix('', 'hello'), 'hello');
  });

  test('a shrinking tail with no shared prefix redraws', () {
    expect(consoleSuffix('abcdef', 'xyz'), isNull);
  });
}
