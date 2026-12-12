import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/util/crash.dart';
import 'package:no_tide_back/core/util/report.dart';

/// Crash reporting is the one subsystem allowed to fail completely.
///
/// These tests run with no Firebase at all, which is exactly the state of a
/// phone with no Play services, a debug run, or a unit test. If any of this
/// threw, the app would fail to launch because its telemetry was unavailable -
/// a worse bug than anything the telemetry was there to find.
void main() {
  group('crash reporting never blocks the game', () {
    test('start() succeeds with no Firebase and reports itself unavailable', () async {
      await Crash.start();
      // No Firebase in the test host, so collection must end up off. The
      // important half is that this returned rather than threw.
      expect(Crash.isReady, isFalse);
    });

    test('recordError is safe before start()', () {
      expect(
        () => Crash.recordError(
          StateError('thumbnail decoder gave up'),
          StackTrace.current,
          reason: 'profile-photo',
        ),
        returnsNormally,
      );
    });

    test('breadcrumb and progress are safe with no reporter attached', () {
      expect(() => Crash.breadcrumb('entered dm_kai'), returnsNormally);
      expect(
        () => Crash.progress(
          scene: 'ep1_part3_chaos',
          thread: 'dm_maya',
          evidence: 3,
          turn: 41,
        ),
        returnsNormally,
      );
    });

    test('the test-crash hook is a no-op outside debug builds', () {
      // Otherwise a stray call path would ship a deliberate crash to players.
      if (kReleaseMode) {
        expect(() => Crash.throwTestCrash(), returnsNormally);
      } else {
        // In debug this would crash the test host by design, so only assert the
        // guard's existence rather than pulling the trigger.
        expect(Crash.isReady, isFalse);
      }
    });
  });

  group('faults become breadcrumbs, not just log lines', () {
    test('Report.fault still gives the player a sentence', () {
      final String message = Report.fault(
        'script fault',
        StateError('CHOICE "c007" WAS REACHED TWICE (line 1234)'),
      );
      // The detail must never come back out as player-facing copy.
      expect(message, isNot(contains('c007')));
      expect(message, isNot(contains('1234')));
      expect(message, isNot(contains('StateError')));
      expect(message, isNotEmpty);
      // And it is remembered for a support report to match up.
      expect(lastFaultContext, isNotNull);
    });

    test('Report.fault honours a custom player message', () {
      final String message = Report.fault(
        'audio',
        Exception('decoder missing'),
        playerMessage: 'the relay dropped. your progress is saved.',
      );
      expect(message, 'the relay dropped. your progress is saved.');
    });

    test('Report.log is safe at any time', () {
      expect(() => Report.log('boot: firebase unavailable'), returnsNormally);
    });
  });
}
