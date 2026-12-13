/// Incremental updates for a bounded console tail.
///
/// The node returns the last few KiB of the guest's serial console, not a
/// cursor, so a client tracks what it has shown and asks for the new part.
/// When the tail has slid past what we showed, the overlap is found and only
/// the new bytes are appended; when nothing overlaps, the caller redraws.
library;

String? consoleSuffix(String shown, String next) {
  if (next == shown) return '';
  if (next.startsWith(shown)) return next.substring(shown.length);
  // Longest suffix of `shown` that is a prefix of `next`.
  final max = shown.length < next.length ? shown.length : next.length;
  for (var n = max; n > 0; n--) {
    if (next.startsWith(shown.substring(shown.length - n))) return next.substring(n);
  }
  return null;
}
