import 'dart:math' as math;

/// Pure maths for the Episode 2 Signal Tuner (spec §5), kept out of the
/// widget so the win/lose rules can be tested without pumping frames.
///
/// Dual-axis phase alignment:
///  * left stick X → player **frequency** (wave stretch),
///  * right stick Y → player **amplitude** (wave height),
///  * both waves advance in time; the player wave's phase *rate* follows its
///    own frequency, so nudging frequency up/down walks the phase into (or
///    out of) alignment — a phase-locked loop the player steers by ear and
///    eye. Matching frequency alone freezes the phase error wherever it is;
///    matching amplitude alone leaves the shape wrong. All three must land.
abstract final class SignalTunerMath {
  /// Frequency range in cycles across the canvas.
  static const double minFrequency = 1.2;
  static const double maxFrequency = 4.2;

  /// Amplitude range as a fraction of half-height.
  static const double minAmplitude = 0.15;
  static const double maxAmplitude = 1.0;

  /// How long a perfect match must be held (spec: 3 continuous seconds).
  static const double holdSecondsToWin = 3.0;

  /// Failed TRANSMIT presses before the 10-second lockout (spec §5).
  static const int failsBeforeLockout = 3;
  static const double lockoutSeconds = 10;

  static double frequencyForStickX(double x) =>
      minFrequency + (x.clamp(-1.0, 1.0) + 1) / 2 * (maxFrequency - minFrequency);

  static double amplitudeForStickY(double y) =>
      minAmplitude + (1 - y.clamp(-1.0, 1.0)) / 2 * (maxAmplitude - minAmplitude);

  /// Smallest signed distance between two phases, in radians (−π…π].
  static double phaseError(double targetPhase, double playerPhase) {
    double delta = (playerPhase - targetPhase) % (2 * math.pi);
    if (delta > math.pi) delta -= 2 * math.pi;
    if (delta < -math.pi) delta += 2 * math.pi;
    return delta;
  }

  /// Total match error 0 (perfect) … ~1 (hopeless). Frequency and amplitude
  /// are normalised to their ranges; phase is normalised to π and weighted
  /// most, because §5 makes timing the hard part.
  static double error({
    required double targetFrequency,
    required double playerFrequency,
    required double targetAmplitude,
    required double playerAmplitude,
    required double targetPhase,
    required double playerPhase,
  }) {
    final double fError =
        ((playerFrequency - targetFrequency) / (maxFrequency - minFrequency)).abs();
    final double aError =
        ((playerAmplitude - targetAmplitude) / (maxAmplitude - minAmplitude)).abs();
    final double pError = phaseError(targetPhase, playerPhase).abs() / math.pi;
    return (fError * 0.3 + aError * 0.3 + pError * 0.4).clamp(0.0, 1.0).toDouble();
  }

  /// Per-difficulty perfect-match tolerance on [error].
  static double toleranceFor(String difficulty) => switch (difficulty.toLowerCase()) {
        'hard' => 0.045,
        'medium' => 0.07,
        _ => 0.10,
      };

  /// 0 = pure static, 1 = crystal clear. Drives wave colour/jaggedness and
  /// the static/tone blend in the tuner screen.
  static double clarity(double errorValue, double tolerance) {
    final double reach = tolerance * 6;
    return (1 - (errorValue / reach).clamp(0.0, 1.0)).toDouble();
  }

  /// Target drift speed (phase rad/s added on top of the wave's own advance)
  /// per difficulty — hard targets wander, easy ones barely move.
  static double driftFor(String difficulty) => switch (difficulty.toLowerCase()) {
        'hard' => 0.55,
        'medium' => 0.32,
        _ => 0.15,
      };

  /// Overall run clock before the packet is declared lost.
  static int secondsFor(String difficulty) =>
      difficulty.toLowerCase() == 'hard' ? 75 : 90;
}
