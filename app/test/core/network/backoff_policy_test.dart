import 'dart:math' as math;

import 'package:bus_app_commuter/core/network/backoff_policy.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('BackoffPolicy', () {
    test('computes deterministic exponential delays capped at maxDelay', () {
      final policy = BackoffPolicy(
        initialDelay: const Duration(seconds: 1),
        maxDelay: const Duration(seconds: 10),
        multiplier: 2.0,
        jitterRatio: 0.0,
      );

      expect(policy.delayForAttempt(1), const Duration(seconds: 1));
      expect(policy.delayForAttempt(2), const Duration(seconds: 2));
      expect(policy.delayForAttempt(3), const Duration(seconds: 4));
      expect(policy.delayForAttempt(4), const Duration(seconds: 8));
      expect(policy.delayForAttempt(5), const Duration(seconds: 10));
      expect(policy.delayForAttempt(12), const Duration(seconds: 10));
    });

    test('applies bounded jitter without exceeding maxDelay', () {
      final policy = BackoffPolicy(
        initialDelay: const Duration(seconds: 2),
        maxDelay: const Duration(seconds: 5),
        multiplier: 2.0,
        jitterRatio: 0.25,
        random: math.Random(42),
      );

      for (var attempt = 1; attempt <= 6; attempt++) {
        final delay = policy.delayForAttempt(attempt);
        expect(delay, greaterThanOrEqualTo(Duration.zero));
        expect(delay, lessThanOrEqualTo(const Duration(seconds: 5)));
      }
    });
  });
}
