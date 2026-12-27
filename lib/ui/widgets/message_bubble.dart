import 'package:flutter/material.dart';

import '../../core/constants/app_config.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/chat_message.dart';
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
    this.showTimestamp = true,
    this.showName = true,
    this.playerName,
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

  /// Whether this message closes its cluster, so it carries the outside
  /// timestamp on the cluster's last bubble. Defaults true for direct
  /// callers.
  final bool showTimestamp;

  /// Whether this message opens its run from one sender, so it carries
  /// the sender name; follow-on bubbles from the same sender stay bare.
  /// Defaults true for direct callers.
  final bool showName;

  /// The player's display name for outgoing sender labels; null draws no
  /// name (legacy direct callers/tests).
  final String? playerName;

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
          showTimestamp: showTimestamp,
          playerName: playerName,
        );
      case MessageType.image:
        return _Incoming(
          message: message,
          isGroup: isGroup,
          showTimestamp: showTimestamp,
          showName: showName,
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
          showTimestamp: showTimestamp,
          showName: showName,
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
          showTimestamp: showTimestamp,
          showName: showName,
          onOpenSender: onOpenSender,
          onDecrypt: onDecrypt,
          onReveal: onReveal,
          glitching: _glitching,
          child: _VideoAttachment(
            message: message,
            onDecrypt: onDecrypt,
            accent: playerAccent,
          ),
        );
      case MessageType.audio:
        return _Incoming(
          message: message,
          isGroup: isGroup,
          showTimestamp: showTimestamp,
          showName: showName,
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
          showTimestamp: showTimestamp,
          showName: showName,
          onOpenSender: onOpenSender,
          onDecrypt: onDecrypt,
          onReveal: onReveal,
          glitching: _glitching,
          child: _glitching
              ? ChromaticText(
                  message.bodyText,
                  style: AppTypography.body.copyWith(
                    fontSize: 15,
                    color: const Color(0xFFE5E5E5),
                  ),
                )
              : Text(
                  message.bodyText,
                  style: AppTypography.body.copyWith(
                    fontSize: 15,
                    color: const Color(0xFFE5E5E5),
                  ),
                ),
        );
    }
  }
}

class _Incoming extends StatelessWidget {
  const _Incoming({
    required this.message,
    required this.isGroup,
    required this.showTimestamp,
    required this.child,
    this.showName = true,
    this.onOpenSender,
    this.onDecrypt,
    this.onReveal,
    this.glitching = false,
  });

  final ChatMessage message;
  final bool isGroup;

  /// Cluster head (see [MessageBubble.showTimestamp]): draw the outside
  /// timestamp under the bubble.
  final bool showTimestamp;

  /// Run head (see [MessageBubble.showName]): the name rides only here.
  final bool showName;
  final Widget child;
  final ValueChanged<String>? onOpenSender;
  final VoidCallback? onDecrypt;
  final ValueChanged<String>? onReveal;

  /// Sender is the `@hallucination` target: name splits (§7).
  final bool glitching;

  @override
  Widget build(BuildContext context) {
    final String name = message.senderNameOverride ??
        (AppConfig.characterNames[message.senderId] ??
            _titleCase(message.senderId));
    // Round 5 §2: bespoke asymmetric bubble (top-left 4px sharp, the
    // other corners 16px), #1E1E1E fill, 1px #333333 stroke. The sender
    // name rides INSIDE the bubble top-left on every message (group and
    // DM alike); the timestamp sits OUTSIDE below, right-aligned, and
    // only cluster heads carry one. While the sender hallucinates,
    // red/blue glow shadows stand in for a channel-split shader.
    final Widget nameLabel = glitching
        ? ChromaticText(
            name,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              color: Color(0xFF8E8E93),
            ),
          )
        : Text(
            name,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 11,
              color: Color(0xFF8E8E93),
            ),
          );
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, right: 44),
      // IntrinsicWidth shrink-wraps the column to the bubble, so the
      // outside timestamp's right edge is the bubble's right edge.
      child: IntrinsicWidth(
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            constraints: const BoxConstraints(maxWidth: 320),
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 11),
            decoration: BoxDecoration(
              color: const Color(0xFF1E1E1E),
              borderRadius: const BorderRadius.only(
                topLeft: Radius.circular(4),
                topRight: Radius.circular(16),
                bottomRight: Radius.circular(16),
                bottomLeft: Radius.circular(16),
              ),
              border: Border.all(color: const Color(0xFF333333), width: 1),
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
                // In a group thread the name is a way into that person's
                // dossier; in a DM it is the same tap, harmlessly.
                if (showName) ...<Widget>[
                  GestureDetector(
                    onTap: onOpenSender == null
                        ? null
                        : () => onOpenSender!(message.senderId),
                    behavior: HitTestBehavior.opaque,
                    child: nameLabel,
                  ),
                  const SizedBox(height: 4),
                ],
                child,
              ],
            ),
          ),
          if (showTimestamp)
            Padding(
              padding: const EdgeInsets.only(top: 4, right: 2),
              child: Align(
                alignment: Alignment.centerRight,
                child: Text(
                  AppLocalizations.formatStoryClock(
                    Localizations.localeOf(context),
                    message.inGameTimestamp,
                  ),
                  style: const TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 11,
                    color: Color(0xFF8E8E93),
                  ),
                ),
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
      ),
    );
  }
}

class _Outgoing extends StatelessWidget {
  const _Outgoing({
    required this.text,
    required this.timestamp,
    required this.showTimestamp,
    this.accent,
    this.playerName,
  });

  final String text;
  final String timestamp;

  /// Cluster head: draw the outside timestamp under the bubble.
  final bool showTimestamp;

  /// Player accent fill (master prompt §2A); legacy slate when null.
  final Color? accent;

  /// Sender label inside the bubble (master prompt §2B); null = no name.
  final String? playerName;

  @override
  Widget build(BuildContext context) {
    // Round 5 §2 (mirrored): top-right 4px sharp, the other corners
    // 16px; a secure-terminal bubble — #1E1E1E fill (never a solid
    // accent block) with a 2px accent ring, white 15px text. The
    // sender name rides inside top-left like every other bubble;
    // the timestamp sits outside below, left-aligned, cluster heads only.
    return Padding(
      padding: const EdgeInsets.only(bottom: 10, left: 56),
      child: Align(
        alignment: Alignment.centerRight,
        // IntrinsicWidth: the timestamp's left edge is the bubble's left
        // edge (see _Incoming), not the padded list edge.
        child: IntrinsicWidth(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: <Widget>[
            Container(
              constraints: const BoxConstraints(maxWidth: 320),
              padding: const EdgeInsets.fromLTRB(14, 9, 14, 11),
              decoration: BoxDecoration(
                color: const Color(0xFF1E1E1E),
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(16),
                  topRight: Radius.circular(4),
                  bottomRight: Radius.circular(16),
                  bottomLeft: Radius.circular(16),
                ),
                border: Border.all(
                  color: accent ?? AppColors.accentTide,
                  width: 2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (playerName != null) ...<Widget>[
                    Text(
                      playerName!.trim().isEmpty ? context.tr('chat.you') : playerName!,
                      style: const TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 11,
                        color: Color(0xFF8E8E93),
                      ),
                    ),
                    const SizedBox(height: 4),
                  ],
                  Text(
                    text,
                    style: AppTypography.body.copyWith(
                      fontSize: 15,
                      color: Colors.white,
                    ),
                  ),
                ],
              ),
            ),
            if (showTimestamp)
              Padding(
                padding: const EdgeInsets.only(top: 4, left: 2),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    AppLocalizations.formatStoryClock(
                      Localizations.localeOf(context),
                      timestamp,
                    ),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 11,
                      color: Color(0xFF8E8E93),
                    ),
                  ),
                ),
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
    // The stamps arrive from the scripts in the reader's language, so
    // the danger check reads the localized words as well as the emoji
    // and the English originals.
    final bool danger = text.contains('⚠') ||
        text.contains('❌') ||
        text.contains('WARNING') ||
        text.contains(context.tr('bubble.warning')) ||
        text.contains('CONNECTION LOST') ||
        text.contains(context.tr('bubble.connection_lost')) ||
        text.contains('INTERFERENCE') ||
        text.contains(context.tr('bubble.interference'));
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
                    title: message.mediaCaption ??
                        context.tr('bubble.attachment'),
                    description: message.mediaCaption,
                    tag: context.tr('bubble.file'),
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
                              context.tr('bubble.not_on_phone'),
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
                          context.tr('bubble.signal_corrupted'),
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
                    context.tr('bubble.try_decrypt'),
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
  const _VideoAttachment({required this.message, this.onDecrypt, this.accent});

  final ChatMessage message;
  final VoidCallback? onDecrypt;

  /// Player accent for the scrubber (master prompt §2C).
  final Color? accent;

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
              : InlineVideoPlayer(
                  assetPath: message.mediaPath ?? '',
                  accent: accent ?? AppColors.accentTide,
                ),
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
