import 'dart:math' as math;

/// Computes bounded exponential backoff delays for network/stream retries.
class BackoffPolicy {
  BackoffPolicy({
    this.initialDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(seconds: 30),
    this.multiplier = 2.0,
    this.jitterRatio = 0.0,
    math.Random? random,
  })  : assert(initialDelay >= Duration.zero, 'initialDelay must be >= 0'),
        assert(maxDelay >= initialDelay, 'maxDelay must be >= initialDelay'),
        assert(multiplier >= 1.0, 'multiplier must be >= 1.0'),
        assert(
          jitterRatio >= 0.0 && jitterRatio <= 1.0,
          'jitterRatio must be between 0.0 and 1.0',
        ),
        _random = random ?? math.Random();

  final Duration initialDelay;
  final Duration maxDelay;
  final double multiplier;
  final double jitterRatio;
  final math.Random _random;

  /// Returns the delay for the given 1-based [attempt] number (`attempt >= 1`).
  Duration delayForAttempt(int attempt) {
    assert(attempt >= 1, 'attempt must be >= 1');
    final normalizedAttempt = attempt < 1 ? 1 : attempt;
    final baseMs = initialDelay.inMilliseconds.toDouble();
    final maxMs = maxDelay.inMilliseconds.toDouble();

    final scaled = baseMs * math.pow(multiplier, normalizedAttempt - 1);
    final cappedMs = math.min(scaled.isFinite ? scaled : maxMs, maxMs);

    if (jitterRatio == 0.0 || cappedMs <= 0) {
      return Duration(milliseconds: cappedMs.round());
    }

    final jitterWindow = cappedMs * jitterRatio;
    final offset = (_random.nextDouble() * 2 - 1) * jitterWindow;
    final jitteredMs = math.max(0.0, math.min(cappedMs + offset, maxMs));
    return Duration(milliseconds: jitteredMs.round());
  }
}
