import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/models/chat_message.dart';

/// Every message type has to survive a save and reload.
///
/// This exists because one did not: [ChatMessage.toJson] writes the enum's own
/// name, and [MessageType.fromId] had a hand-written list that spelled the
/// player-reply case differently. A player reply therefore came back from the
/// local mirror as plain text, which renders as an incoming bubble labelled
/// "player" instead of the right-aligned outgoing one — the player's own words
/// appearing to have been said by someone else.
void main() {
  group('ChatMessage round trip', () {
    for (final MessageType type in MessageType.values) {
      test('${type.name} survives toJson -> fromJson', () {
        final ChatMessage original = ChatMessage(
          scriptMessageId: 'm_${type.name}',
          threadId: 'group_island',
          senderId: 'abigail',
          messageType: type,
          bodyText: 'a line',
          sequenceOrder: 4,
          mediaFile: 'img_abigail_candid_deck.jpg',
          mediaCaption: 'caption',
          isEncrypted: true,
          isDecrypted: false,
          audioDuration: '00:06',
          reactionEmoji: '❤',
          reactionTargetId: 'm001',
          inGameTimestamp: '02:41',
          senderNameOverride: 'Abi',
        );

        final ChatMessage restored = ChatMessage.fromJson(original.toJson());

        expect(restored.messageType, type,
            reason: 'MessageType.${type.name} did not round trip — check the '
                'spelling in MessageType.fromId against the enum name that '
                'toJson writes');
        expect(restored.bodyText, original.bodyText);
        expect(restored.mediaFile, original.mediaFile);
        expect(restored.isEncrypted, isTrue);
        expect(restored.reactionEmoji, original.reactionEmoji);
        expect(restored.inGameTimestamp, original.inGameTimestamp);
      });
    }

    test('a persisted player reply still renders as the player', () {
      final ChatMessage reply = ChatMessage(
        scriptMessageId: 'p_1',
        threadId: 'dm_kai',
        senderId: 'player',
        messageType: MessageType.playerReply,
        bodyText: "I'm not leaving you out there",
        sequenceOrder: 9,
        inGameTimestamp: '02:44',
      );

      final ChatMessage restored = ChatMessage.fromJson(reply.toJson());

      expect(restored.isPlayer, isTrue);
      expect(restored.messageType, MessageType.playerReply);
    });
  });
}
