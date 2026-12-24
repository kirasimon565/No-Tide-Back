import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/constants/character_dossier.dart';
import '../../core/theme/app_colors.dart';
import '../../models/cast_member.dart';
import '../../models/chat_thread.dart';
import '../../models/phone_os.dart' show CharacterPresence;
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/edge_swipe_back.dart';
import '../widgets/ntb_status_bar.dart';

/// One character's dossier — an Intel File (round 15 redesign).
///
/// The page used to be a handwritten case sheet on a teal backdrop: script
/// faces, a tagline, an opening line, a gallery of sent photos, a "what you
/// know" clue list and a hallucination vignette. The redesign replaces all of
/// that with the clean native look of the Profile/Settings screens: solid
/// `#0F0F0F`, Inter throughout (JetBrainsMono only for the Data Points
/// labels), white headers on `#8E8E93` body grey. There is deliberately no
/// cursive anywhere on this screen.
///
/// Layout, top to bottom:
///
///  * **Header.** 84px circular avatar whose ring is the character's trust
///    band colour — red ≤ 3, yellow 4–6 (and untracked), green ≥ 7, the same
///    bands the inbox rules use — never the player's custom frame. Name at
///    24px bold white, pronouns 14px grey beneath, close X top-right.
///  * **Trust bar.** The hero element: a full red → yellow → green gradient
///    track with a white marker at the current trust fraction, `Trust` at
///    the left and the trust word at the right. Hidden when the story does
///    not track this person (Mom/Chloe in a fresh run have no `trust_*`).
///  * **A Summary** — the bio's first paragraph (`visibleBio`), 15px grey.
///  * **B Data Points** — STATUS / CONNECTION / LAST SEEN as label-left,
///    value-right rows; monospace labels, white values.
///  * **C Timeline** — THEN → NOW role lines, where the cast file has them.
///  * **D Locked Intel** — the one secret, on a darker card with a warning
///    border and a lock. Locked it says so in italic grey; once the script
///    raises its flag it shows the secret text. Tapping it does nothing —
///    this is a read-only file.
///  * **E Voice** — their signature line as a quote with a 2px accent rule.
///
/// The anti-spoiler gating still lives in [CharacterDossier]: every word
/// here is derived from the player's own save, so nothing reveals itself
/// before the story reaches it. The sent-photo gallery, the clue list and
/// the hallucination overlay are gone from this screen by design (round
/// 15); the underlying models are untouched.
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
const Color _card = Color(0xFF1C1C1E);
const Color _cardBorder = Color(0xFF333333);
const Color _lockedBg = Color(0xFF121212);
const Color _warning = Color(0xFFFF6B35);
const Color _grey = Color(0xFF8E8E93);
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
  void _close() {
    unawaited(ref.read(hapticsServiceProvider).closeThud());
    Navigator.of(context).maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final CastMember? member = CastDirectory.byId(widget.characterId);
    if (member == null) {
      return _NoFile(characterId: widget.characterId);
    }

    final GameScreenState game = ref.watch(gameStateProvider);
    final CharacterDossier dossier = CharacterDossier.of(
      member,
      // The save's variable map is the run: `trust_*` and every script flag
      // the story has raised so far. Nothing is guessed from the profile.
      flags: game.save?.variables ?? const <String, dynamic>{},
      evidence: game.evidence,
    );

    final Color accent = AppColors.forCharacter(member.id);
    final int? trust = dossier.trust;
    final Color trustColor = _trustColorFor(trust);
    // Live presence beats the static dossier line when the story has placed
    // this person (`@location` / offline under an `@environment`, §4).
    final CharacterPresence presence = game.presenceFor(member.id);
    final bool hasLivePresence =
        presence.online || presence.lastSeenLabel.isNotEmpty;

    final String status = _statusFor(member, game, presence);
    // CONNECTION is the first phrase of the relation line: "your cousin —
    // the one who gets seated in the middle of the boat" files as a data
    // point, not a sentence.
    final String connection = dossier.relation.split('—').first.trim();
    final String lastSeen = hasLivePresence &&
            presence.lastSeenLabel.isNotEmpty
        ? presence.lastSeenLabel
        : (dossier.lastSeen.isEmpty ? 'no sighting on file' : dossier.lastSeen);

    final List<CastField> timeline = <CastField>[
      for (final String label in const <String>['THEN', 'NOW'])
        for (final CastField field in member.fields)
          if (field.label.toUpperCase() == label) field,
    ];

    final List<Widget> dataRows = <Widget>[
      _DataRow(label: 'STATUS', value: status),
      if (connection.isNotEmpty)
        _DataRow(label: 'CONNECTION', value: connection),
      _DataRow(label: 'LAST SEEN', value: lastSeen),
    ];

    // The five Intel File cards, in order. Cards with no data behind them
    // (Chloe has no THEN/NOW and no secret) are simply not filed.
    final List<Widget> cards = <Widget>[
      if (dossier.visibleBio.isNotEmpty)
        _IntelCard(
          header: 'Summary',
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
      _IntelCard(
        header: 'Data Points',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            for (int i = 0; i < dataRows.length; i++) ...<Widget>[
              if (i > 0) const SizedBox(height: 12),
              dataRows[i],
            ],
          ],
        ),
      ),
      if (timeline.isNotEmpty)
        _IntelCard(
          header: 'Timeline',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              for (int i = 0; i < timeline.length; i++) ...<Widget>[
                if (i > 0) const SizedBox(height: 12),
                _TimelineRow(
                  label: timeline[i].label.toUpperCase(),
                  value: timeline[i].value,
                ),
              ],
            ],
          ),
        ),
      if (dossier.secretPrompt.isNotEmpty)
        _LockedIntelCard(dossier: dossier),
      if (member.voice != null && member.voice!.isNotEmpty)
        _IntelCard(
          header: 'Voice',
          accentBar: accent,
          child: Text(
            member.voice!,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 16,
              height: 1.45,
              color: _white,
            ),
          ),
        ),
    ];

    return Scaffold(
      backgroundColor: _bg,
      body: EdgeSwipeBack(
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              NtbStatusBar(game: game),
              // ------------------------------------------------ header
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    _TrustRingAvatar(
                      assetPath: AssetCatalog.avatar(member.id),
                      initials: _initialsFrom(member.name),
                      ringColor: trustColor,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Text(
                              member.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontFamily: 'Inter',
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                                height: 1.15,
                                color: _white,
                              ),
                            ),
                            if (member.pronouns.isNotEmpty) ...<Widget>[
                              const SizedBox(height: 4),
                              Text(
                                member.pronouns,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontFamily: 'Inter',
                                  fontSize: 14,
                                  color: _grey,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    IconButton(
                      onPressed: _close,
                      tooltip: 'Close',
                      icon: const Icon(
                        Icons.close,
                        size: 22,
                        color: _white,
                      ),
                    ),
                  ],
                ),
              ),
              // ------------------------------------------------ trust bar
              // The hero element. Absent only when the run does not track
              // trust for this person at all — a marker invented for an
              // untracked number would argue with the ring beside it.
              if (trust != null)
                _TrustBar(trust: trust, word: dossier.trustWord),
              // ------------------------------------------------ cards
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                  children: <Widget>[
                    for (int i = 0; i < cards.length; i++) ...<Widget>[
                      if (i > 0) const SizedBox(height: 12),
                      cards[i],
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Reachable or Offline, read from the state the game already keeps: the
  /// thread's own presence, the live presence map, and the one disappearance
  /// the story performs. Jessica is the case this has to get right — the
  /// file has to stop saying "reachable" once she has been framed in public.
  String _statusFor(
    CastMember member,
    GameScreenState game,
    CharacterPresence presence,
  ) {
    if (member.id == 'jessica' &&
        (game.save?.variables['jessica_framed_public'] as bool? ?? false)) {
      return 'Offline';
    }
    if (presence.online) return 'Reachable';
    final ChatThread? thread = game.thread('dm_${member.id}');
    if (thread == null) return 'Offline';
    return switch (thread.onlineStatus) {
      ThreadStatus.online || ThreadStatus.typing => 'Reachable',
      ThreadStatus.offline => 'Offline',
    };
  }
}

/// The 84px header portrait: a circle in the trust band colour. This ring is
/// the dossier's own signal — it never uses the player's designer frame,
/// which belongs to Home, the Profile modal and Customize only.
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
        color: _card,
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

/// The hero trust bar: `Trust` left, the trust word right, and below them
/// the full red → yellow → green spectrum with a white marker standing at
/// the current fraction. The marker's geometry is
/// [CharacterDossier.trustFractionFor], the same mapping the word beside it
/// is read from, so the two cannot drift apart.
class _TrustBar extends StatelessWidget {
  const _TrustBar({required this.trust, required this.word});

  final int trust;
  final String word;

  @override
  Widget build(BuildContext context) {
    final double fraction =
        CharacterDossier.trustFractionFor(trust).clamp(0.0, 1.0);
    final String label = word.isEmpty
        ? word
        : '${word[0].toUpperCase()}${word.substring(1)}';
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              const Text(
                'Trust',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                  color: _grey,
                ),
              ),
              const Spacer(),
              Text(
                label,
                style: const TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                  color: _white,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            height: 12,
            child: CustomPaint(
              painter: _TrustBarPainter(fraction),
            ),
          ),
        ],
      ),
    );
  }
}

/// Paints the spectrum track (6px, centred in the 12px box) and the white
/// marker (3px, standing 3px proud top and bottom so it reads at a glance).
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
    final double x =
        (fraction * size.width).clamp(1.5, size.width - 1.5);
    final Rect marker = Rect.fromLTWH(x - 1.5, 0, 3, size.height);
    canvas.drawRRect(
      RRect.fromRectAndRadius(marker, const Radius.circular(1.5)),
      Paint()..color = _white,
    );
  }

  @override
  bool shouldRepaint(_TrustBarPainter old) => old.fraction != fraction;
}

/// One stacked Intel File card: `#1C1C1E`, 12px radius, 1px `#333333`
/// border, a 14px bold white header over the body. [accentBar] swaps the
/// plain border treatment for the Voice card's 2px accent rule down the
/// left edge, drawn inside the hairline border so the corner radius stays
/// clean.
class _IntelCard extends StatelessWidget {
  const _IntelCard({
    required this.header,
    required this.child,
    this.accentBar,
  });

  final String header;
  final Widget child;
  final Color? accentBar;

  @override
  Widget build(BuildContext context) {
    final Widget body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          header,
          style: const TextStyle(
            fontFamily: 'Inter',
            fontSize: 14,
            fontWeight: FontWeight.bold,
            color: _white,
          ),
        ),
        const SizedBox(height: 10),
        child,
      ],
    );
    final Color? bar = accentBar;
    if (bar == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: _card,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _cardBorder),
        ),
        child: body,
      );
    }
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: _card,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _cardBorder),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Stack(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
              child: body,
            ),
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 2,
              child: Container(color: bar),
            ),
          ],
        ),
      ),
    );
  }
}

/// One Data Points row: monospace label left, white value right — a
/// terminal readout line, not a sentence.
class _DataRow extends StatelessWidget {
  const _DataRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        // Wide enough for "CONNECTION" in mono and never allowed to wrap:
        // a broken label reads as a rendering fault.
        SizedBox(
          width: 118,
          child: Text(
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
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 14,
              height: 1.35,
              color: _white,
            ),
          ),
        ),
      ],
    );
  }
}

/// One Timeline row: the THEN/NOW label in grey, the role it names in white.
class _TimelineRow extends StatelessWidget {
  const _TimelineRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        SizedBox(
          width: 52,
          child: Text(
            label,
            maxLines: 1,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              letterSpacing: 1.4,
              color: _grey,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(
              fontFamily: 'Inter',
              fontSize: 15,
              height: 1.35,
              color: _white,
            ),
          ),
        ),
      ],
    );
  }
}

/// Card D — the one thing this person has not told you yet.
///
/// Deliberately unlike the other cards: darker `#121212`, a red-orange
/// warning border, a lock at the top-left. Locked, the body is the single
/// italic grey line; once the script raises the secret's flag it opens and
/// shows the secret text. It opens on the story's schedule only — never on
/// a tap, a purchase or a slider. Tapping the card is a no-op: this screen
/// is read-only, and a locked line that wiggled on tap would be a lie.
class _LockedIntelCard extends StatelessWidget {
  const _LockedIntelCard({required this.dossier});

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
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: _warning),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    open ? Icons.lock_open_rounded : Icons.lock_rounded,
                    size: 18,
                    color: _warning,
                  ),
                  const SizedBox(width: 8),
                  const Text(
                    'Locked Intel',
                    style: TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                      color: _white,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                open
                    ? dossier.secretText
                    : 'Still locked — story has not reached this yet.',
                style: TextStyle(
                  fontFamily: 'Inter',
                  fontSize: 15,
                  height: 1.45,
                  fontStyle: open ? FontStyle.normal : FontStyle.italic,
                  color: open ? _white : _grey,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The page for a character id the cast does not know.
///
/// It still has to look like the rest of the file system — a player who
/// taps a broken thread should see a missing file, not a console error.
class _NoFile extends StatelessWidget {
  const _NoFile({required this.characterId});

  final String characterId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: _bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 8, 0),
              child: Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      'No file',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: 'Inter',
                        fontSize: 24,
                        fontWeight: FontWeight.bold,
                        color: _white,
                      ),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    tooltip: 'Close',
                    icon: const Icon(
                      Icons.close,
                      size: 22,
                      color: _white,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                children: <Widget>[
                  Text(
                    'Nobody on the island answers to '
                    '"${characterId.replaceAll('_', ' ')}".',
                    style: const TextStyle(
                      fontFamily: 'Inter',
                      fontSize: 15,
                      height: 1.45,
                      color: _grey,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Whoever this is, they were never in the group chat. '
                    'The thread may be older than the dossier.',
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
