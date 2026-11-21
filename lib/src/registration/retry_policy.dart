import 'dart:math';

import 'package:meta/meta.dart';

/// Exponential backoff with jitter.
@immutable
class RetryPolicy {
  /// Creates a policy.
  const RetryPolicy({
    this.first = const Duration(seconds: 2),
    this.max = const Duration(minutes: 5),
    this.maxAttempts = 8,
  });

  /// Wait before the second attempt.
  final Duration first;

  /// Longest wait.
  final Duration max;

  /// Attempts before giving up until the next trigger.
  final int maxAttempts;

  /// The wait after failed [attempt] (1-based): doubling from [first],
  /// capped at [max], scaled by a random 50–100 %.
  Duration delayAfter(int attempt, Random random) {
    final base = first * pow(2, attempt - 1).toInt();
    final capped = base > max ? max : base;
    return capped * (0.5 + random.nextDouble() * 0.5);
  }
}
