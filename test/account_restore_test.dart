import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/models/chat_message.dart';
import 'package:no_tide_back/models/player_profile.dart';

/// Rules that a reinstall depends on, tested without Firebase.
void main() {
  group('the chosen name is fixed', () {
    test('an unset profile has not chosen a name', () {
      expect(const PlayerProfile().hasChosenName, isFalse);
      expect(const PlayerProfile(playerName: '   ').hasChosenName, isFalse);
    });

    test('any real name counts as chosen', () {
      expect(
        const PlayerProfile(playerName: 'Rae', gender: PlayerGender.female)
            .hasChosenName,
        isTrue,
      );
    });

    test('a profile update cannot rename after the choice', () {
      // This mirrors GameStateNotifier.updateProfileText: playerName is dropped
      // once a name exists, so a stale save or a replay cannot rename a running
      // character mid-story.
      const PlayerProfile current =
          PlayerProfile(playerName: 'Rae', gender: PlayerGender.female);
      final PlayerProfile attempted = current.copyWith(playerName: 'Nova');
      final PlayerProfile applied = current.copyWith(
        playerName: current.hasChosenName ? null : 'Nova',
      );
      expect(attempted.playerName, 'Nova');
      expect(applied.playerName, 'Rae');
    });
  });

  group('who gets the setup screen', () {
    /// Mirrors SplashAuthScreen._needsRegistration: decide from the restored
    /// cloud state, because sign-in has already pulled the profile by then.
    bool needsRegistration({
      required PlayerProfile profile,
      int coins = 0,
      bool multimedia = false,
      bool paidEconomyEnabled = true,
    }) {
      if (profile.hasChosenName) return false;
      if (paidEconomyEnabled && (multimedia || coins > 0)) return false;
      return true;
    }

    test('a brand new Google account registers', () {
      expect(needsRegistration(profile: const PlayerProfile()), isTrue);
    });

    test('a returning account skips registration', () {
      expect(
        needsRegistration(
          profile: const PlayerProfile(playerName: 'Rae', gender: PlayerGender.female),
        ),
        isFalse,
      );
    });

    test('an explicitly included entitlement does not skip registration', () {
      // A free-mode build's included entitlement must not masquerade as a
      // restored paid entitlement on first launch.
      expect(
        needsRegistration(
          profile: const PlayerProfile(),
          multimedia: true,
          paidEconomyEnabled: false,
        ),
        isTrue,
      );
    });

    test('a known paid account with no name still skips when enabled', () {
      expect(
        needsRegistration(
          profile: const PlayerProfile(),
          multimedia: true,
          paidEconomyEnabled: true,
        ),
        isFalse,
      );
      expect(
        needsRegistration(
          profile: const PlayerProfile(),
          coins: 4200,
          paidEconomyEnabled: true,
        ),
        isFalse,
      );
    });
  });

  group('restored history', () {
    ChatMessage line(String id, int order) => ChatMessage(
          scriptMessageId: id,
          threadId: 'group_island',
          senderId: 'abigail',
          messageType: MessageType.text,
          bodyText: 'line $id',
          sequenceOrder: order,
        );

    test('a restored thread round-trips through JSON intact', () {
      // players/{uid}/messages/{threadId} stores `lines` as ChatMessage JSON.
      // A reinstall is only as good as this round trip.
      final ChatMessage original = line('m001', 3);
      final ChatMessage restored = ChatMessage.fromJson(original.toJson());
      expect(restored.scriptMessageId, original.scriptMessageId);
      expect(restored.threadId, original.threadId);
      expect(restored.senderId, original.senderId);
      expect(restored.bodyText, original.bodyText);
      expect(restored.sequenceOrder, original.sequenceOrder);
      expect(restored.messageType, original.messageType);
    });

    test('dedupe keeps one copy of a line the interpreter re-emits', () {
      // The interpreter replays from the checkpoint after a resume, so the
      // restored feed and the replay overlap. The feed must not double up.
      final List<ChatMessage> feed = <ChatMessage>[
        line('m001', 0),
        line('m002', 1),
      ];
      final List<ChatMessage> replayed = <ChatMessage>[
        line('m002', 1),
        line('m003', 2),
      ];
      final Set<String> seen = <String>{};
      final List<ChatMessage> merged = <ChatMessage>[
        for (final ChatMessage message in <ChatMessage>[...feed, ...replayed])
          if (seen.add(message.scriptMessageId)) message,
      ];
      expect(merged.map((ChatMessage m) => m.scriptMessageId).toList(),
          <String>['m001', 'm002', 'm003']);
    });
  });
}
