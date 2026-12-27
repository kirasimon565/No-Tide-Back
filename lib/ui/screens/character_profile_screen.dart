import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/i18n/app_localizations.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/constants/character_dossier.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/cast_member.dart';
import '../../models/chat_thread.dart';
import '../../models/phone_os.dart' show CharacterPresence;
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/ntb_status_bar.dart';

/// One character's dossier — laid out exactly like the player's own
/// profile (round 13), because that is what it is: a profile page for
/// somebody else, in the same form, not a case sheet stapled to cards.
///
/// Round 15 first rebuilt this as stacked "Intel File" cards; that read
/// as a diary — bordered journal entries with a header stamped on each —
/// rather than a profile. The correction rebuilds it on the Profile
/// screen's own pattern, piece for piece:
///
///  * the thin white X on its own row, swipe-down to dismiss;
///  * the header band — 84px avatar, name centred beside it (Caveat, the
///    one handwriting voice the Profile screen keeps, for the name
///    only), pronouns under it, the role as the monospace third line
///    where the Profile puts its account reference;
///  * the single sagging curved divider under the identity band;
///  * then plain fields: a 13px grey label above a simple `#1C1C1E`
///    boxed value, exactly like the Profile's locked name field and its
///    "One line about you" box — read-only here, because this file is
///    written by the story, not by the player.
///
/// What the fields hold is unchanged: the trust gradient sits as the
/// first field under the divider (the avatar ring is the trust band
/// colour, never the player's designer frame), Summary is the bio's
/// first paragraph in its box, STATUS / CONNECTION / LAST SEEN are the
/// Data Points fields, THEN/NOW are Timeline fields, the secret is the
/// one boxed field with a warning border, and Voice is the quote box.
/// The anti-spoiler gating still lives in [CharacterDossier].
class CharacterProfileScreen extends ConsumerStatefulWidget {
  const CharacterProfileScreen({required this.characterId, super.key});

  final String characterId;

  @override
  ConsumerState<CharacterProfileScreen> createState() =>
      _CharacterProfileScreenState();
}

// ------------------------------------------------------------ palette
// The round 13–15 OS surfaces: solid charcoal, iOS greys, no teal.
const Color _bg = Color(0xFF0F0F0F);
const Color _field = Color(0xFF1C1C1E);
const Color _fieldBorder = Color(0xFF333333);
const Color _lockedBg = Color(0xFF121212);
const Color _warning = Color(0xFFFF6B35);
const Color _grey = Color(0xFF8E8E93);
const Color _dim = Color(0xFF6E6E73);
const Color _white = Color(0xFFFFFFFF);

// Trust bands, matching the inbox rules exactly: green ≥ 7, yellow 4–6 or
// untracked, red ≤ 3.
const Color _trustRed = Color(0xFFFF3B30);
const Color _trustYellow = Color(0xFFFFCC00);
const Color _trustGreen = Color(0xFF34C759);

Color _trustColorFor(int? trust) {
  if (trust != null && trust >= 7) return _trustGreen;
  if (trust == null || trust >= 4) return _trustYellow;
  return _trustRed;
}

String _initialsFrom(String value) {
  final List<String> parts = value
      .trim()
      .split(RegExp(r'\s+'))
      .where((String p) => p.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts.first.substring(0, 1).toUpperCase();
  return (parts.first.substring(0, 1) + parts.last.substring(0, 1))
      .toUpperCase();
}

class _CharacterProfileScreenState
    extends ConsumerState<CharacterProfileScreen> {
  final ScrollController _scrollController = ScrollController();

  /// Swipe-down-to-dismiss bookkeeping, copied from the Profile modal:
  /// where the drag began and whether the sheet was already scrolled (a
  /// mid-page downward scroll must never pop the page).
  double? _dragStartY;
  double _dragStartOffset = 0;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _close() {
    unawaited(ref.read(hapticsServiceProvider).closeThud());
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final GameScreenState game = ref.watch(gameStateProvider);
    final CastMember? member =
        CastDirectory.byIdFor(widget.characterId, context.l10n);
    if (member == null) {
      return _NoFile(characterId: widget.characterId, game: game);
    }

    final CharacterDossier dossier = CharacterDossier.of(
      member,
      // The save's variable map is the run: `trust_*` and every script flag
      // the story has raised so far. Nothing is guessed from the profile.
      flags: game.save?.variables ?? const <String, dynamic>{},
      evidence: game.evidence,
      l10n: context.l10n,
    );

    final Color accent = AppColors.forCharacter(member.id);
    final int? trust = dossier.trust;
    final Color trustColor = _trustColorFor(trust);
    // Live presence is the only last-seen source: the story engine stamps
    // it (`@location` / offline under an `@environment`, §4). Until a
    // sighting lands, the dossier honestly has none on file.
    final CharacterPresence presence = game.presenceFor(member.id);
    // "Known" needs more than a seeded thread row: until the story has
    // placed this person (a presence stamp) or a line has actually been
    // exchanged, the dossier honestly reads Location Unknown — the
    // seeded rows sit offline and would otherwise cry Signal Lost for
    // people the story has not touched yet.
    final bool hasExchanged = ref
        .read(gameStateProvider.notifier)
        .messagesFor('dm_${member.id}')
        .isNotEmpty;

    final _ProfileStatus status =
        _statusFor(member, game, presence, hasExchanged: hasExchanged);
    // CONNECTION is the first sentence of the relation line: "your cousin.
    // The one who gets seated in the middle of the boat" files as a field
    // value, not a sentence.
    final String connection =
        dossier.relation.split(RegExp(r'[.]')).first.trim();
    final String lastSeen = presence.lastSeenLabel.isNotEmpty
        ? presence.lastSeenLabel
        : context.tr('profile.dossier.no_sighting');

    final List<CastField> timeline = <CastField>[
      for (final String label in const <String>['THEN', 'NOW'])
        for (final CastField field in member.fields)
          if (field.label.toUpperCase() == label) field,
    ];

    return Scaffold(
      backgroundColor: _bg,
      body: EdgeSwipeBack(
        child: Listener(
          behavior: HitTestBehavior.opaque,
          onPointerDown: (PointerDownEvent e) {
            _dragStartY = e.position.dy;
            _dragStartOffset =
                _scrollController.hasClients ? _scrollController.offset : 0;
          },
          onPointerUp: (PointerUpEvent e) {
            final double? startY = _dragStartY;
            _dragStartY = null;
            if (startY != null &&
                e.position.dy - startY > 110 &&
                _dragStartOffset < 4) {
              _close();
            }
          },
          onPointerCancel: (PointerCancelEvent _) => _dragStartY = null,
          child: SafeArea(
            bottom: false,
            child: Column(
              children: <Widget>[
                NtbStatusBar(game: game),
                // The close X: thin white, 24px, top-right on its own row,
                // exactly as on the Profile modal.
                Align(
                  alignment: Alignment.centerRight,
                  child: IconButton(
                    onPressed: _close,
                    tooltip: context.tr('common.close'),
                    icon: const Icon(
                      Icons.close,
                      size: 24,
                      color: _white,
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    controller: _scrollController,
                    // Explicit always-scrollable physics: at the smallest
                    // viewport (360x640) every section below Summary must
                    // stay reachable by drag, whatever the platform default.
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(24, 2, 24, 32),
                    children: <Widget>[
                      // ------------------------------ identity band
                      // The Profile header: avatar, then the name column
                      // centred against it. The ring carries the trust
                      // band colour; the mono third line carries the role
                      // where the Profile carries its account reference.
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: <Widget>[
                          _TrustRingAvatar(
                            assetPath: AssetCatalog.avatar(member.id),
                            initials: _initialsFrom(member.name),
                            ringColor: trustColor,
                          ),
                          const SizedBox(width: 18),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                // The one handwriting voice on this screen,
                                // kept for the name only — the Profile rule.
                                Text(
                                  member.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: AppTypography.script,
                                    fontSize: 24,
                                    color: _white,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  member.pronouns.replaceAll(' / ', '/'),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'Inter',
                                    fontSize: 14,
                                    color: _grey,
                                  ),
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  member.role.trim().toUpperCase(),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontFamily: 'JetBrainsMono',
                                    fontSize: 12,
                                    color: _grey,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      // The single curved divider (trapezoid language).
                      const SizedBox(
                        height: 14,
                        child: CustomPaint(
                          painter: _CurvedDividerPainter(),
                        ),
                      ),
                      const SizedBox(height: 28),

                      // ------------------------------ trust
                      // The gradient sits as the first field under the
                      // divider: `Trust` as the grey field label, the word
                      // at the right in bold white. Absent only when the
                      // run tracks no trust for this person — a marker
                      // invented for an untracked number would argue with
                      // the ring beside it.
                      if (trust != null) ...<Widget>[
                        Row(
                          children: <Widget>[
                            Text(
                              context.tr('profile.dossier.trust'),
                              style: TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 13,
                                color: _grey,
                              ),
                            ),
                            const Spacer(),
                            Text(
                              switch (dossier.trustWord) {
                                'wary' =>
                                  context.tr('profile.trust_word.wary'),
                                'careful' =>
                                  context.tr('profile.trust_word.careful'),
                                'steady' =>
                                  context.tr('profile.trust_word.steady'),
                                'warm' =>
                                  context.tr('profile.trust_word.warm'),
                                'trusted' =>
                                  context.tr('profile.trust_word.trusted'),
                                _ => _capitalised(dossier.trustWord),
                              },
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 14,
                                fontWeight: FontWeight.bold,
                                color: _white,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        SizedBox(
                          width: double.infinity,
                          height: 12,
                          child: CustomPaint(
                            painter: _TrustBarPainter(
                              CharacterDossier.trustFractionFor(trust)
                                  .clamp(0.0, 1.0),
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),
                      ],

                      // ------------------------------ summary
                      _FieldLabel(context.tr('profile.dossier.summary')),
                      const SizedBox(height: 14),
                      _FieldBox(
                        child: Text(
                          dossier.visibleBio,
                          style: const TextStyle(
                            fontFamily: 'Inter',
                            fontSize: 15,
                            height: 1.45,
                            color: _grey,
                          ),
                        ),
                      ),
                      const SizedBox(height: 28),

                      // ------------------------------ data points
                      _SectionHeader(context.tr('profile.dossier.data_points')),
                      const SizedBox(height: 4),
                      _SectionSubtitle(
                        context.tr('profile.dossier.data_sub'),
                      ),
                      const SizedBox(height: 14),
                      _DataField(
                        label: context.tr('profile.dossier.status'),
                        value: status.label,
                        valueColor: status.color,
                      ),
                      const SizedBox(height: 24),
                      if (connection.isNotEmpty) ...<Widget>[
                        _DataField(label: context.tr('profile.dossier.connection'), value: connection),
                        const SizedBox(height: 24),
                      ],
                      _DataField(label: context.tr('profile.dossier.last_seen'), value: lastSeen),
                      if (timeline.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 28),

                        // ------------------------------ timeline
                        _SectionHeader(context.tr('profile.dossier.timeline')),
                        const SizedBox(height: 4),
                        _SectionSubtitle(context.tr('profile.dossier.timeline_sub')),
                        const SizedBox(height: 14),
                        for (int i = 0; i < timeline.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(height: 24),
                          _DataField(
                            label: switch (timeline[i].label.toUpperCase()) {
                              'THEN' => context.tr('profile.dossier.then'),
                              'NOW' => context.tr('profile.dossier.now'),
                              _ => timeline[i].label.toUpperCase(),
                            },
                            value: timeline[i].value,
                          ),
                        ],
                      ],
                      if (dossier.secretPrompt.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 28),

                        // ------------------------------ locked intel
                        _SectionHeader(context.tr('profile.dossier.locked_intel')),
                        const SizedBox(height: 4),
                        _SectionSubtitle(
                          context.tr('profile.dossier.locked_intel_sub'),
                        ),
                        const SizedBox(height: 14),
                        _LockedField(dossier: dossier),
                      ],
                      if (member.voice != null &&
                          member.voice!.isNotEmpty) ...<Widget>[
                        const SizedBox(height: 28),

                        // ------------------------------ voice
                        _SectionHeader(context.tr('profile.dossier.voice')),
                        const SizedBox(height: 4),
                        _SectionSubtitle(context.tr('profile.dossier.voice_sub')),
                        const SizedBox(height: 14),
                        _VoiceField(quote: member.voice!, accent: accent),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Status is read from live state, never the static dossier: reachable
  /// when presence/their relay says they are there, signal lost when the
  /// jammer is up or their relay has gone dark (Jessica framed in public
  /// is the case this has to get right), location unknown until the story
  /// has placed them at all.
  _ProfileStatus _statusFor(
    CastMember member,
    GameScreenState game,
    CharacterPresence presence, {
    bool hasExchanged = false,
  }) {
    const Color reachable = Color(0xFF30D158);
    const Color lost = Color(0xFFFF6961);
    const Color unknown = Color(0xFF8E8E93);
    _ProfileStatus signalLost() =>
        _ProfileStatus(context.tr('profile.dossier.signal_lost'), lost);
    if (member.id == 'jessica' &&
        (game.save?.variables['jessica_framed_public'] as bool? ?? false)) {
      return signalLost();
    }
    final ChatThread? thread = game.thread('dm_${member.id}');
    final bool known = presence.online ||
        presence.lastSeenLabel.isNotEmpty ||
        hasExchanged;
    if (!known) {
      return _ProfileStatus(
        context.tr('profile.dossier.location_unknown'),
        unknown,
      );
    }
    if (game.signalLost) return signalLost();
    if (presence.online) {
      return _ProfileStatus(
        context.tr('profile.dossier.reachable'),
        reachable,
      );
    }
    if (thread == null) return signalLost();
    return switch (thread.onlineStatus) {
      ThreadStatus.online || ThreadStatus.typing => _ProfileStatus(
          context.tr('profile.dossier.reachable'),
          reachable,
        ),
      ThreadStatus.offline => signalLost(),
    };
  }
}

/// A dossier status line: the word plus the colour its state earns.
class _ProfileStatus {
  const _ProfileStatus(this.label, this.color);

  final String label;
  final Color color;
}

String _capitalised(String word) => word.isEmpty
    ? word
    : '${word[0].toUpperCase()}${word.substring(1)}';

/// The 84px header portrait: a circle in the trust band colour. This ring
/// is the dossier's own signal — it never uses the player's designer
/// frame, which belongs to Home, the Profile modal and Customize only.
class _TrustRingAvatar extends StatelessWidget {
  const _TrustRingAvatar({
    required this.assetPath,
    required this.initials,
    required this.ringColor,
  });

  final String assetPath;
  final String initials;
  final Color ringColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 84,
      height: 84,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: _field,
        border: Border.all(color: ringColor, width: 3),
      ),
      child: ClipOval(
        child: Image.asset(
          assetPath,
          fit: BoxFit.cover,
          cacheWidth: 252,
          errorBuilder: (BuildContext _, Object __, StackTrace? ___) =>
              Center(
                child: Text(
                  initials,
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: ringColor,
                  ),
                ),
              ),
        ),
      ),
    );
  }
}

/// Paints the spectrum track (6px, centred in the 12px box) and the white
/// marker (3px, standing 3px proud top and bottom so it reads at a glance).
/// The marker's geometry is [CharacterDossier.trustFractionFor], the same
/// mapping the word beside it is read from, so the two cannot drift apart.
class _TrustBarPainter extends CustomPainter {
  const _TrustBarPainter(this.fraction);

  final double fraction;

  static const List<Color> _stops = <Color>[
    _trustRed,
    _trustYellow,
    _trustGreen,
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final Rect track = Rect.fromLTWH(0, 3, size.width, 6);
    final Paint paint = Paint()
      ..shader = const LinearGradient(colors: _stops).createShader(track);
    canvas.drawRRect(
      RRect.fromRectAndRadius(track, const Radius.circular(3)),
      paint,
    );
    final double x = (fraction * size.width).clamp(1.5, size.width - 1.5);
    final Rect marker = Rect.fromLTWH(x - 1.5, 0, 3, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(marker, const Radius.circular(1.5)),
      Paint()..color = _white,
    );
  }

  @override
  bool shouldRepaint(_TrustBarPainter old) => old.fraction != fraction;
}

/// The curved divider under the identity band: one 1px `#262626` arc
/// sagging across the width — copied from the Profile screen, trapezoid
/// language and all.
class _CurvedDividerPainter extends CustomPainter {
  const _CurvedDividerPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = Path()
      ..moveTo(0, 3)
      ..quadraticBezierTo(size.width / 2, size.height + 6, size.width, 3);
    canvas.drawPath(
      path,
      Paint()
        ..color = const Color(0xFF262626)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1,
    );
  }

  @override
  bool shouldRepaint(_CurvedDividerPainter old) => false;
}

/// A section heading in the Profile screen's voice: 18px bold white with
/// a quiet italic subtitle under it (its "Saved to Device" pattern).
class _SectionHeader extends StatelessWidget {
  const _SectionHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 18,
          fontWeight: FontWeight.bold,
          color: _white,
        ),
      );
}

class _SectionSubtitle extends StatelessWidget {
  const _SectionSubtitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 12,
          fontStyle: FontStyle.italic,
          color: _dim,
        ),
      );
}

/// A field's grey label — the Profile screen's `_FieldLabel`, verbatim:
/// 13px Inter, `#8E8E93`, no tracking, no caps-lock shouting.
class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: const TextStyle(
          fontFamily: 'Inter',
          fontSize: 13,
          color: _grey,
        ),
      );
}

/// One read-only boxed field, in the Profile screen's field decoration:
/// `#1C1C1E` fill, 12px radius, 1px `#333333` border, 14px inset — the
/// box its locked name sits in, minus the keyboard.
class _FieldBox extends StatelessWidget {
  const _FieldBox({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(minHeight: 48),
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: _field,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _fieldBorder),
      ),
      child: child,
    );
  }
}

/// One Data Points / Timeline field: a monospace label over its boxed
/// value. The label is the one place mono is allowed on this screen —
/// a terminal readout sitting where the Profile puts its grey labels.
class _DataField extends StatelessWidget {
  const _DataField({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;

  /// Value tint (the status line earns green/red/grey); field white default.
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: 'JetBrainsMono',
            fontSize: 12,
            letterSpacing: 0.5,
            color: _grey,
          ),
        ),
        const SizedBox(height: 14),
        _FieldBox(
          child: Text(
            value,
            style: TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              color: valueColor ?? _white,
            ),
          ),
        ),
      ],
    );
  }
}

/// The one secret, as a boxed field with a warning border: darker
/// `#121212`, a red-orange edge, the lock at the top-left of the box.
/// Locked, the body is the single italic grey line; once the script
/// raises the secret's flag it opens and shows the secret text. It opens
/// on the story's schedule only — never on a tap, a purchase or a
/// slider. Tapping the field is a no-op: this profile is read-only, and
/// a locked line that wiggled on tap would be a lie.
class _LockedField extends StatelessWidget {
  const _LockedField({required this.dossier});

  final CharacterDossier dossier;

  @override
  Widget build(BuildContext context) {
    final bool open = dossier.secretRevealed && dossier.secretText.isNotEmpty;
    return Material(
      color: _lockedBg,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        // No-op by design, locked or open: the flag, not the tap, opens it.
        onTap: () {},
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _warning),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 2),
                child: Icon(
                  open ? Icons.lock_open_rounded : Icons.lock_rounded,
                  size: 18,
                  color: _warning,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  open
                      ? dossier.secretText
                      : context.tr('profile.dossier.still_locked'),
                  style: TextStyle(
                    fontFamily: 'Inter',
                    fontSize: 15,
                    height: 1.45,
                    fontStyle: open ? FontStyle.normal : FontStyle.italic,
                    color: open ? _white : _grey,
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

/// The Voice field: the quote in its box, behind a 2px character-accent
/// rule down the inside of the left edge.
class _VoiceField extends StatelessWidget {
  const _VoiceField({required this.quote, required this.accent});

  final String quote;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _field,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _fieldBorder),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 14, 14),
              child: Text(
                quote,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 16,
                  height: 1.45,
                  color: _white,
                ),
              ),
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 2,
              child: Container(color: accent),
            ),
          ],
        ),
      ),
    );
  }
}

/// The page for a character id the cast does not know, in the same
/// Profile chrome: status bar, thin white X, the curved divider — a
/// missing file, not a console error.
class _NoFile extends StatelessWidget {
  const _NoFile({required this.characterId, required this.game});

  final String characterId;
  final GameScreenState game;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            NtbStatusBar(game: game),
            Align(
              alignment: Alignment.centerRight,
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                tooltip: context.tr('common.close'),
                icon: const Icon(
                  Icons.close,
                  size: 24,
                  color: _white,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 2, 24, 32),
                children: <Widget>[
                  Text(
                    context.tr('profile.dossier.no_file'),
                    style: TextStyle(
                      fontFamily: AppTypography.script,
                      fontSize: 24,
                      color: _white,
                    ),
                  ),
                  const SizedBox(height: 20),
                  const SizedBox(
                    height: 14,
                    child: CustomPaint(
                      painter: _CurvedDividerPainter(),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(
                    context.l10n.tf(
                      'profile.dossier.no_file_body1',
                      <String, Object?>{
                        'name': characterId.replaceAll('_', ' '),
                      },
                    ),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 15,
                      height: 1.45,
                      color: _grey,
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    context.tr('profile.dossier.no_file_body2'),
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 15,
                      height: 1.45,
                      color: _grey,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
