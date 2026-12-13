import 'package:flutter_test/flutter_test.dart';
import 'package:peervps/core/format.dart';

void main() {
  test('credits render micros with grouping and sign', () {
    expect(credits(1500000), '1.50');
    expect(credits(-1500000), '-1.50');
    expect(credits(0), '0.00');
    expect(credits(1234567890, 0), '1,235');
    expect(credits(1234567890, 4), '1,234.5679');
  });

  test('per hour price scales per second price', () {
    expect(perHour(150), '0.54 cr/h');
    expect(perHour(1000000), '3,600.00 cr/h');
  });

  test('memory switches to GiB above 1024 MiB', () {
    expect(mib(512), '512 MiB');
    expect(mib(1024), '1 GiB');
    expect(mib(4096), '4 GiB');
    expect(mib(1536), '1.5 GiB');
  });

  test('network rates and byte sizes', () {
    expect(bytesPerSec(0), '0.0 B/s');
    expect(bytesPerSec(1500), '1.5 KB/s');
    expect(bytesPerSec(25000000), '25 MB/s');
    expect(bytes(644245094), '614 MiB');
    expect(bytes(1073741824), '1.0 GiB');
  });

  test('clock formats local time', () {
    final at = DateTime(2026, 12, 13, 9, 5, 7);
    expect(clock(at.millisecondsSinceEpoch ~/ 1000), '09:05:07');
    expect(clockMs(at.millisecondsSinceEpoch), '09:05:07');
  });

  test('percent and tail', () {
    expect(percent(99.964), '99.96 %');
    expect(tail([1, 2, 3, 4], 2), [3, 4]);
    expect(tail([1], 2), [1]);
  });
}
