import 'package:flutter/foundation.dart';

import 'crash.dart';

/// The one place a fault becomes something the player sees.
///
/// Two rules, learned from the surfaces that got this wrong:
///
///  1. **The detail goes to the log, never to the screen.** A raw Dart exception
///     on the registration plate, or `SCRIPT FAULT: CHOICE "c007" WAS REACHED
///     TWICE (line 1234)` rendered at 30px in the episode-card typeface, tells a
///     player nothing they can act on and looks broken.
///  2. **An error is never silent.** `bootError` was written on an interpreter
///     fault and read by no widget at all, so the screen simply stopped with no
///     explanation. Faults are surfaced through [playerFault] now.
abstract final class Report {
  /// Logs [error] in full and returns the line to show the player.
  ///
  /// [playerMessage] is what a person can act on. Anything technical belongs in
  /// [context], which is written to the log with the error.
  static String fault(
    String context,
    Object error, {
    String playerMessage =
        'Something went wrong on our side. Nothing has been lost.',
  }) {
    log('$context: $error');
    // Everything that reaches here is a real fault the player survived, which
    // makes it exactly the kind of report that gets a bug fixed before it turns
    // into a crash. Recorded as a breadcrumb rather than a crash so a single
    // widget hiccup does not read as an epidemic.
    Crash.breadcrumb('fault: $context');
    return playerMessage;
  }

  /// A line for the log only. Used by the boot sequence, where the player is not
  /// looking at an error screen but the reason still needs to survive.
  static void log(String message) {
    debugPrint('[nontide] $message');
  }
}

/// The last fault worth telling the player about, for breadcrumbs in a support
/// report. Released builds do not show this; it exists so a crash log line and a
/// player's description can be matched up.
String? lastFaultContext;
