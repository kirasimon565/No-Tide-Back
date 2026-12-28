import 'package:flutter/foundation.dart';

import '../core/constants/asset_catalog.dart';

enum MessageType {
  text,
  image,
  video,
  audio,
  system,
  thought,
  reaction,
  attachmentDoc,

  /// A player pick rendered into the thread (@reply resolution).
  playerReply;

  /// Resolves a persisted type id back to its enum case.
  ///
  /// Derived from the enum rather than hand-listed, because the hand-listed
  /// version drifted twice: `toJson` writes the enum's own name (`playerReply`,
  /// `attachmentDoc`) and the switch spelled them `player_reply`/`document`, so
  /// two cases came back from the local mirror as plain text. A player's own
  /// reply then rendered as an incoming bubble from "player", and a filed
  /// document rendered as a bare line of text.
  ///
  /// Matching ignores case, underscores and dashes, so every spelling this
  /// codebase has ever written still resolves.
  static MessageType fromId(String? id) {
    final String key =
        (id ?? '').toLowerCase().replaceAll('_', '').replaceAll('-', '');
    for (final MessageType type in MessageType.values) {
      if (type.name.toLowerCase() == key) return type;
    }
    // Older builds wrote these two by hand.
    return switch (key) {
      'doc' || 'document' => MessageType.attachmentDoc,
      _ => MessageType.text,
    };
  }
}

/// One rendered line in a thread — the local mirror of everything the
/// interpreter has already executed. Persisted as JSON in an AppDatabase
/// document; the shape is intentionally identical to the Isar collection spec
/// from the design document (isarId / scriptMessageId / sequenceOrder...).
@immutable
class ChatMessage {
  const ChatMessage({
    required this.scriptMessageId,
    required this.threadId,
    required this.senderId,
    required this.messageType,
    required this.bodyText,
    required this.sequenceOrder,
    this.mediaFile,
    this.mediaCaption,
    this.isEncrypted = false,
    this.isDecrypted = false,
    this.audioDuration,
    this.reactionEmoji,
    this.reactionTargetId,
    this.inGameTimestamp = '',
    this.senderNameOverride,
    this.runId = '',
  });

  /// Stable id from the script (`m001`, `mm_p1_f1_msg`, ...) or generated for
  /// player replies (`p_<millis>`).
  final String scriptMessageId;
  final String threadId;
  final String senderId;
  final MessageType messageType;
  final String bodyText;

  /// Source-order position used to sort this thread's timeline.
  final int sequenceOrder;

  /// Bare file name as written in the script (e.g. `img_maya_pier_selfie.jpg`).
  final String? mediaFile;
  final String? mediaCaption;
  final bool isEncrypted;
  final bool isDecrypted;
  final String? audioDuration;
  final String? reactionEmoji;

  /// For @react_message: which script message id the emoji attaches to.
  final String? reactionTargetId;
  final String inGameTimestamp;
  final String? senderNameOverride;

  /// Which playthrough produced this line.
  ///
  /// The script ids are the same on every run, so a replayed conversation is
  /// indistinguishable from the first one without this. It is what lets the cloud
  /// copy refuse to hand a finished run back to a fresh one.
  final String runId;

  /// Identity of one delivered script instruction.
  ///
  /// Script ids are useful labels, but they are not guaranteed unique: Part 3
  /// reuses `m137_17` and `m137_18` for two different group-chat lines. The
  /// source order distinguishes those instructions, and a replay of the same
  /// instruction retains the same key.
  String get deliveryKey => '$scriptMessageId\u0000$sequenceOrder';

  bool get isPlayer => senderId == 'player';

  String? get mediaPath =>
      mediaFile == null ? null : AssetCatalog.resolve(mediaFile!);

  bool get isImage =>
      messageType == MessageType.image || messageType == MessageType.attachmentDoc;
  bool get isVideo => messageType == MessageType.video;
  bool get isAudio => messageType == MessageType.audio;

  /// Encrypted media that has not been decrypted yet renders the glitch plate.
  bool get needsDecryption => isEncrypted && !isDecrypted;

  ChatMessage copyWith({
    bool? isDecrypted,
    String? bodyText,
    String? mediaCaption,
    String? inGameTimestamp,
    int? sequenceOrder,
    String? runId,
  }) =>
      ChatMessage(
        scriptMessageId: scriptMessageId,
        threadId: threadId,
        senderId: senderId,
        messageType: messageType,
        bodyText: bodyText ?? this.bodyText,
        sequenceOrder: sequenceOrder ?? this.sequenceOrder,
        mediaFile: mediaFile,
        mediaCaption: mediaCaption ?? this.mediaCaption,
        isEncrypted: isEncrypted,
        isDecrypted: isDecrypted ?? this.isDecrypted,
        audioDuration: audioDuration,
        reactionEmoji: reactionEmoji,
        reactionTargetId: reactionTargetId,
        inGameTimestamp: inGameTimestamp ?? this.inGameTimestamp,
        senderNameOverride: senderNameOverride,
        runId: runId ?? this.runId,
      );

  Map<String, dynamic> toJson() => <String, dynamic>{
        'scriptMessageId': scriptMessageId,
        'threadId': threadId,
        'senderId': senderId,
        'messageType': messageType.name,
        'bodyText': bodyText,
        'sequenceOrder': sequenceOrder,
        'mediaFile': mediaFile,
        'mediaCaption': mediaCaption,
        'isEncrypted': isEncrypted,
        'isDecrypted': isDecrypted,
        'audioDuration': audioDuration,
        'reactionEmoji': reactionEmoji,
        'reactionTargetId': reactionTargetId,
        'inGameTimestamp': inGameTimestamp,
        if (runId.isNotEmpty) 'runId': runId,
        'senderNameOverride': senderNameOverride,
      };

  factory ChatMessage.fromJson(Map<String, dynamic> json) => ChatMessage(
        scriptMessageId: json['scriptMessageId'] as String,
        threadId: json['threadId'] as String,
        senderId: (json['senderId'] as String?) ?? 'system',
        messageType: MessageType.fromId(json['messageType'] as String?),
        bodyText: (json['bodyText'] as String?) ?? '',
        sequenceOrder: (json['sequenceOrder'] as num?)?.toInt() ?? 0,
        mediaFile: json['mediaFile'] as String?,
        mediaCaption: json['mediaCaption'] as String?,
        isEncrypted: (json['isEncrypted'] as bool?) ?? false,
        isDecrypted: (json['isDecrypted'] as bool?) ?? false,
        audioDuration: json['audioDuration'] as String?,
        reactionEmoji: json['reactionEmoji'] as String?,
        reactionTargetId: json['reactionTargetId'] as String?,
        inGameTimestamp: (json['inGameTimestamp'] as String?) ?? '',
        runId: (json['runId'] as String?) ?? '',
        senderNameOverride: json['senderNameOverride'] as String?,
      );
}
