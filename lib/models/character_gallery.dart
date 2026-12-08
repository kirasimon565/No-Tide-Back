import '../core/constants/asset_catalog.dart';
import 'chat_message.dart';
import 'evidence_item.dart';

/// One photograph a character has sent, as the dossier's gallery shows it.
class GalleryShot {
  const GalleryShot({
    required this.assetPath,
    required this.fileName,
    required this.caption,
    required this.senderId,
  });

  /// Resolved path into the bundle.
  final String assetPath;

  /// Bare file name, for the full-size viewer's artefact line.
  final String fileName;

  /// What they said about it, if they said anything.
  final String caption;

  /// Who sent it. The gallery can hold a group thread's photographs, and the
  /// full-size view names the person rather than "a photograph".
  final String senderId;
}

/// Every photograph a character has sent, in the order the story sent them.
///
/// Derived, never stored: the ledger of messages the player has already
/// received *is* the gallery. That matters for two reasons.
///
///  * A character cannot send a picture before the story sends it. The gallery
///    is therefore a record of the run, exactly like [CharacterDossier.known],
///    and no second list can spoil a beat the script has not reached.
///  * Nothing has to be written when an image arrives. An `@image` already lands
///    in the message mirror; a gallery that kept its own copy would be another
///    thing to persist, migrate and get out of step.
abstract final class CharacterGallery {
  /// Photographs [characterId] sent.
  ///
  /// [threads] maps thread id to everything received in it. Direct messages
  /// belong to the person they are named after; the island group belongs to
  /// everyone who spoke in it, so its pictures are matched by sender instead.
  static List<GalleryShot> forCharacter(
    String characterId, {
    required Map<String, List<ChatMessage>> threads,
  }) {
    if (characterId.isEmpty) return const <GalleryShot>[];
    final String id = characterId.toLowerCase();
    final List<GalleryShot> shots = <GalleryShot>[];

    for (final MapEntry<String, List<ChatMessage>> entry in threads.entries) {
      final bool ownThread = entry.key == 'dm_$id' || entry.key == id;
      for (final ChatMessage message in entry.value) {
        if (!_isPhoto(message)) continue;
        // A direct message's picture is theirs whether or not the sender id
        // matches: the script occasionally writes a DM from a helper id.
        if (!ownThread && message.senderId.toLowerCase() != id) continue;
        final String? path = message.mediaPath;
        if (path == null || path.isEmpty) continue;
        shots.add(
          GalleryShot(
            assetPath: path,
            fileName: message.mediaFile ?? path.split('/').last,
            caption: message.mediaCaption ?? '',
            senderId: message.senderId,
          ),
        );
      }
    }

    shots.sort((GalleryShot a, GalleryShot b) => a.fileName.compareTo(b.fileName));
    return List<GalleryShot>.unmodifiable(shots);
  }

  /// Exhibits this person is the source of, which carry their own photograph.
  ///
  /// A filed exhibit is a different thing from a message — the player keeps it
  /// in the vault — but it is also a picture *of that person's run*, and the
  /// board already links evidence to characters. Included so a character whose
  /// photographs were all filed rather than messaged does not present an empty
  /// gallery.
  static List<GalleryShot> exhibitsFor(
    String characterId, {
    required List<EvidenceItem> evidence,
  }) {
    final String id = characterId.toLowerCase();
    return <GalleryShot>[
      for (final EvidenceItem item in evidence)
        if ((item.imageAsset ?? '').isNotEmpty &&
            (item.sourceCharacter ?? '').toLowerCase() == id)
          GalleryShot(
            assetPath: AssetCatalog.resolve(item.imageAsset!),
            fileName: item.imageAsset!,
            caption: item.title,
            senderId: id,
          ),
    ];
  }

  /// A photograph, not a locked attachment, not a document, not a video.
  ///
  /// Encrypted-but-undecrypted media is skipped deliberately: the gallery is
  /// meant to be looked at, and a slot that always shows the glitch plate is
  /// noise. It appears the moment the player wins the puzzle that opens it,
  /// because that is when the message becomes viewable.
  static bool _isPhoto(ChatMessage message) {
    if (!message.isImage) return false;
    if (message.messageType == MessageType.attachmentDoc) return false;
    if (message.needsDecryption) return false;
    return true;
  }
}
