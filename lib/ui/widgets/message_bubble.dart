import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/chat_message.dart';
import '../widgets/common_widgets.dart';
import '../widgets/glitch_effects.dart';
import '../widgets/media_viewer_overlay.dart';

/// Renders one line of the thread according to its directive type.
class MessageBubble extends StatelessWidget {
  const MessageBubble({
    required this.message,
    required this.isGroup,
    this.onDecrypt,
    this.onReveal,
    this.onOpenSender,
    this.playerAccent,
    this.hallucinatingCharacter,
    super.key,
  });

  final ChatMessage message;
  final bool isGroup;
  final VoidCallback? onDecrypt;
  final ValueChanged<String>? onReveal;

  /// The player's chosen UI accent (spec §4): outgoing bubbles fill with it.
  /// Null keeps the legacy slate-terminal outgoing colour (old callers/tests).
  final Color? playerAccent;

  /// `@hallucination` target (spec §7): this sender's name and text split.
  final String? hallucinatingCharacter;

  bool get _glitching =>
      hallucinatingCharacter != null &&
      message.senderId.toLowerCase() == hallucinatingCharacter;

  /// Opens the sender's dossier. Only the group thread shows a sender name, so
  /// this is what makes that name live there.
  final ValueChanged<String>? onOpenSender;

  @override
  Widget build(BuildContext context) {
    switch (message.messageType) {
      case MessageType.system:
        return _SystemBanner(text: message.bodyText);
      case MessageType.thought:
        return _ThoughtCard(text: message.bodyText);
      case MessageType.playerReply:
        return _Outgoing(
          text: message.bodyText,
          timestamp: message.inGameTimestamp,
          accent: playerAccent,
        );
      case MessageType.image:
        return _Incoming(
          message: message,
          isGroup: isGroup,
          onOpenSender: onOpenSender,
          onDecrypt: onDecrypt,
          onReveal: onReveal,
          glitching: _glitching,
          child: _ImageAttachment(message: message, onDecrypt: onDecrypt, onReveal: onReveal),
        );
      case MessageType.attachmentDoc:
        return _Incoming(
          message: message,
          isGroup: isGroup,
          onOpenSender: onOpenSender,
          onDecrypt: onDecrypt,
          onReveal: onReveal,
          glitching: _glitching,
          child: _ImageAttachment(message: message, onDecrypt: onDecrypt, onReveal: onReveal),
        );
      case MessageType.video:
        return _Incoming(
          message: message,
          isGroup: isGroup,
          onOpenSender: onOpenSender,
          onDecrypt: onDecrypt,
          onReveal: onReveal,
          glitching: _glitching,
          child: _VideoAttachment(message: message, onDecrypt: onDecrypt),
        );
      case MessageType.audio:
        return _Incoming(
          message: message,
          isGroup: isGroup,
          onOpenSender: onOpenSender,
          onDecrypt: onDecrypt,
          onReveal: onReveal,
          glitching: _glitching,
          child: AudioWaveformBubble(
            assetPath: message.mediaPath ?? '',
            duration: message.audioDuration ?? '00:06',
            caption: message.mediaCaption,
            accent: AppColors.forCharacter(message.senderId),
          ),
        );
      case MessageType.reaction:
        return _SystemBanner(text: '${message.senderId} reacted ${message.reactionEmoji ?? '❤'}');
      case MessageType.text:
        return _Incoming(
          message: message,
          isGroup: isGroup,
          onOpenSender: onOpenSender,
          onDecrypt: onDecrypt,
          onReveal: onReveal,
          glitching: _glitching,
          child: _glitching
              ? ChromaticText(
                  message.bodyText,
                  style: AppTypography.body.copyWith(color: AppColors.bubbleIncomingTextEp2),
                )
              : Text(
                  message.bodyText,
                  style: AppTypography.body.copyWith(color: AppColors.bubbleIncomingTextEp2),
                ),
        );
    }
  }
}

class _Incoming extends StatelessWidget {
  const _Incoming({
    required this.message,
    required this.isGroup,
    required this.child,
    this.onOpenSender,
    this.onDecrypt,
    this.onReveal,
    this.glitching = false,
  });

  final ChatMessage message;
  final bool isGroup;
  final Widget child;
  final ValueChanged<String>? onOpenSender;
  final VoidCallback? onDecrypt;
  final ValueChanged<String>? onReveal;

  /// Sender is the `@hallucination` target: name splits (§7).
  final bool glitching;

  @override
  Widget build(BuildContext context) {
    final Color accent = AppColors.forCharacter(message.senderId);
    final String name = message.senderNameOverride ??
        (AppConfig.characterNames[message.senderId] ??
            _titleCase(message.senderId));

    return Padding(
      padding: const EdgeInsets.only(bottom: 10, right: 44),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (isGroup)
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 5),
              child: GestureDetector(
                // In a group thread every name is a way into that person's
                // dossier: tapping a message would open the thread's own
                // dossier, which is the wrong person.
                onTap: onOpenSender == null
                    ? null
                    : () => onOpenSender!(message.senderId),
                behavior: HitTestBehavior.opaque,
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: glitching
                      ? ChromaticText(
                          name,
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 14,
                            color: accent,
                          ),
                        )
                      : Text(
                          name,
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 14,
                            color: accent,
                            decoration: onOpenSender == null
                                ? null
                                : TextDecoration.underline,
                            decorationColor: accent.withValues(alpha: 0.45),
                            decorationStyle: TextDecorationStyle.dotted,
                          ),
                        ),
                ),
              ),
            ),
          Container(
            constraints: const BoxConstraints(maxWidth: 320),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            // Spec §3 shape: 12px corners (slightly irregular per corner for
            // the hand-drawn feel) with a 1px stroke, fill #1E1E1E. While the
            // sender hallucinates, red/blue glow shadows offset ±3px stand in
            // for a channel-split shader the bubble text already performs.
            decoration: BoxDecoration(
              color: AppColors.bubbleIncomingEp2,
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(10),
                bottomRight: Radius.circular(12),
                bottomLeft: Radius.circular(8),
              ),
              border: Border.all(
                color: AppColors.divider.withValues(alpha: 0.85),
                width: 1,
              ),
              boxShadow: glitching
                  ? const <BoxShadow>[
                      BoxShadow(color: Color(0x66FF2B2B), offset: Offset(3, 0), blurRadius: 2),
                      BoxShadow(color: Color(0x662B7CFF), offset: Offset(-3, 0), blurRadius: 2),
                    ]
                  : null,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                child,
                const SizedBox(height: 5),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      message.inGameTimestamp,
                      style: AppTypography.scriptCaption.copyWith(fontSize: 12),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (message.reactionEmoji != null)
            Padding(
              padding: const EdgeInsets.only(left: 8, top: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: AppColors.surfaceCard,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.divider, width: 0.6),
                ),
                child: Text(
                  message.reactionEmoji!,
                  style: const TextStyle(fontSize: 11),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Outgoing extends StatelessWidget {
  const _Outgoing({required this.text, required this.timestamp, this.accent});

  final String text;
  final String timestamp;

  /// Player accent fill (spec §3/§4); legacy outgoing colour when null.
  final Color? accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 56),
      child: Align(
        alignment: Alignment.centerRight,
        child: Container(
          constraints: const BoxConstraints(maxWidth: 320),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: accent ?? AppColors.bubbleOutgoing,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(10),
              topRight: Radius.circular(12),
              bottomRight: Radius.circular(8),
              bottomLeft: Radius.circular(12),
            ),
            border: Border.all(
              color: (accent ?? AppColors.accentTide).withValues(alpha: 0.35),
              width: 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Text(
                text,
                style: AppTypography.body.copyWith(
                  color: accent != null ? Colors.white : null,
                ),
              ),
              const SizedBox(height: 5),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    timestamp,
                    style: AppTypography.scriptCaption.copyWith(
                      fontSize: 12,
                      color: accent != null
                          ? Colors.white.withValues(alpha: 0.75)
                          : AppColors.accentTide.withValues(alpha: 0.7),
                    ),
                  ),
                  const SizedBox(width: 5),
                  const ReadReceipt(),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SystemBanner extends StatelessWidget {
  const _SystemBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final bool danger = text.contains('WARNING') ||
        text.contains('❌') ||
        text.contains('CONNECTION LOST') ||
        text.contains('INTERFERENCE');
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 12),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: danger
                ? AppColors.accentCrimson.withValues(alpha: 0.10)
                : AppColors.surfaceCard.withValues(alpha: 0.6),
            borderRadius: BorderRadius.circular(2),
            border: Border.all(
              color: danger
                  ? AppColors.accentCrimson.withValues(alpha: 0.45)
                  : AppColors.divider,
              width: 0.7,
            ),
          ),
          child: Text(
            text,
            textAlign: TextAlign.center,
            style: AppTypography.systemBanner.copyWith(
              color: danger ? AppColors.accentCrimson : AppColors.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

class _ThoughtCard extends StatelessWidget {
  const _ThoughtCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.accentTide.withValues(alpha: 0.04),
          // No borderRadius here: BoxDecoration forbids a non-uniform Border
          // together with rounded corners.
          border: Border(
            left: BorderSide(
              color: AppColors.accentTide.withValues(alpha: 0.45),
              width: 2,
            ),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Icon(
              Icons.visibility_outlined,
              size: 13,
              color: AppColors.accentTide.withValues(alpha: 0.55),
            ),
            const SizedBox(width: 9),
            Expanded(child: Text(text, style: AppTypography.thought)),
          ],
        ),
      ),
    );
  }
}

class _ImageAttachment extends StatelessWidget {
  const _ImageAttachment({
    required this.message,
    this.onDecrypt,
    this.onReveal,
  });

  final ChatMessage message;
  final VoidCallback? onDecrypt;
  final ValueChanged<String>? onReveal;

  @override
  Widget build(BuildContext context) {
    final bool encrypted = message.needsDecryption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GestureDetector(
          onTap: encrypted
              ? null
              : () => showMediaViewer(
                    context,
                    imagePath: message.mediaPath ?? '',
                    fileName: message.mediaFile,
                    title: message.mediaCaption ?? 'Attachment',
                    description: message.mediaCaption,
                    tag: 'FILE',
                  ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(2),
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Container(
                  height: 168,
                  width: 250,
                  decoration: BoxDecoration(
                    color: AppColors.surfaceElevated,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: encrypted
                      ? Image.asset(
                          'assets/images/overlays/overlay_vhs_static.png',
                          fit: BoxFit.cover,
                          errorBuilder: (BuildContext context, Object error, StackTrace? stack) =>
                              Container(
                            alignment: Alignment.center,
                            color: AppColors.surfaceElevated,
                            child: Text(
                              'not on the phone',
                              style: AppTypography.scriptCaption.copyWith(fontSize: 13),
                            ),
                          ),
                        )
                      // Spec §3: images resolve through a 0.5s decrypt glitch.
                      : DecryptingImage(
                          assetPath: message.mediaPath ?? '',
                          width: 250,
                          height: 168,
                        ),
                ),
                if (encrypted)
                  Container(
                    color: Colors.black.withValues(alpha: 0.45),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        const Icon(Icons.lock_rounded, color: AppColors.accentTide, size: 20),
                        const SizedBox(height: 8),
                        Text(
                          'signal corrupted',
                          textAlign: TextAlign.center,
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 13,
                            color: AppColors.accentTide,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (message.mediaCaption != null && message.mediaCaption!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 7),
          Text(
            message.mediaCaption!,
            style: AppTypography.bodySmall.copyWith(fontSize: 12, height: 1.45),
          ),
        ],
        if (encrypted && onDecrypt != null) ...<Widget>[
          const SizedBox(height: 9),
          // A written offer, not a Material button: the bubble is a note from
          // whoever sent it, and this is the line you can press.
          GestureDetector(
            onTap: onDecrypt,
            behavior: HitTestBehavior.opaque,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    'try to decrypt it',
                    style: AppTypography.scriptBody.copyWith(
                      fontSize: 18,
                      color: AppColors.accentTide,
                    ),
                  ),
                  const SizedBox(width: 7),
                  const Icon(
                    Icons.terminal_rounded,
                    size: 15,
                    color: AppColors.accentTide,
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _VideoAttachment extends StatelessWidget {
  const _VideoAttachment({required this.message, this.onDecrypt});

  final ChatMessage message;
  final VoidCallback? onDecrypt;

  @override
  Widget build(BuildContext context) {
    final bool encrypted = message.needsDecryption;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 250,
          height: 160,
          child: encrypted
              ? GestureDetector(
                  onTap: onDecrypt,
                  child: Stack(
                    alignment: Alignment.center,
                    children: <Widget>[
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(9),
                          child: Image.asset(
                            'assets/images/overlays/overlay_vhs_static.png',
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.55),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppColors.accentTide),
                        ),
                        child: Text(
                          'encrypted',
                          style: AppTypography.scriptCaption.copyWith(
                            fontSize: 15,
                            color: AppColors.accentTide,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : InlineVideoPlayer(assetPath: message.mediaPath ?? ''),
        ),
        if (message.mediaCaption != null && message.mediaCaption!.isNotEmpty) ...<Widget>[
          const SizedBox(height: 7),
          Text(
            message.mediaCaption!,
            style: AppTypography.scriptCaption.copyWith(
              fontSize: 15,
              height: 1.4,
            ),
          ),
        ],
      ],
    );
  }
}

String _titleCase(String value) {
  if (value.isEmpty) return value;
  return value.substring(0, 1).toUpperCase() + value.substring(1);
}
