import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/asset_catalog.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/constants/character_dossier.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/cast_member.dart';
import '../../models/chat_thread.dart';
import '../../models/phone_os.dart' show CharacterPresence;
import '../../models/character_gallery.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/app_providers.dart';
import '../../providers/game_state_provider.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';
import '../widgets/media_viewer_overlay.dart';
import '../widgets/ntb_status_bar.dart';

/// One character's dossier — the page the player keeps on someone.
///
/// What it holds, and why each thing is here:
///
///  * **how they are connected to you.** Nothing said Beatrice was your cousin
///    or Maya your oldest friend, and those are the relationships the later
///    betrayals are built on.
///  * **data points, not a biography.** Status, connection and last seen: three
///    facts, read in a glance. The bio paragraph was the longest text on any
///    screen in the game and the least read — a dossier tells you what is on
///    file, it does not write an essay about a person. The prose still exists
///    in `cast_directory.dart`; it is no longer printed here.
///  * **what they have sent you.** Every photograph that arrives in a
///    conversation is saved to that person's gallery (see [CharacterGallery]),
///    so the page fills up as the story does.
///  * **their own words, last.** The one line that is theirs stays at the foot
///    of the page, under the pictures.
///  * **a trust word.** The game already tracks `trust_*` for every choice; a
///    profile that never mentions it makes those choices feel cosmetic.
///  * **what you know.** The clues already filed that point at this person, so
///    the suspect funnel can be followed without a notebook.
///  * **last seen and the wristband colour.** A time, a wing and a band colour
///    are what a missing-person notice looks like, and Jessica's disappearance
///    lands harder once you have been reading hers all night.
///  * **one locked line.** "Something she hasn't told the group." It opens when
///    the story reaches it — never bought with coins.
///
/// And the rule over all of it: nothing here spoils the episode. Every revealed
/// line is gated on the script's own flags (see [CharacterDossier]).
class CharacterProfileScreen extends ConsumerStatefulWidget {
  const CharacterProfileScreen({required this.characterId, super.key});

  final String characterId;

  @override
  ConsumerState<CharacterProfileScreen> createState() =>
      _CharacterProfileScreenState();
}

class _CharacterProfileScreenState
    extends ConsumerState<CharacterProfileScreen> {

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
    // Episode 2 hallucination (§4): this dossier may be the glitching one.
    final bool hallucinatingThis = game.hallucinatingCharacter == member.id;
    // Live presence beats the static dossier line when the story has placed
    // this person (`@location` / offline under an `@environment`, §4).
    final CharacterPresence presence = game.presenceFor(member.id);
    final bool hasLivePresence =
        presence.online || presence.lastSeenLabel.isNotEmpty;
    final String opening = _openingLine(member);
    final List<CastField> extras = _extras(member);
    // Everything this person has sent, photos first: their messages, then any
    // filed exhibit they are the source of.
    final List<GalleryShot> gallery = <GalleryShot>[
      ...CharacterGallery.forCharacter(
        member.id,
        threads: ref.read(gameStateProvider.notifier).receivedMessages,
      ),
      ...CharacterGallery.exhibitsFor(member.id, evidence: game.evidence),
    ];

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: Stack(
        children: <Widget>[
          Positioned.fill(
            child: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              // The game's status bar, on the dossier as on every other screen:
              // the clock and the balance, so the page never hides the run.
              NtbStatusBar(
                game: game),
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: member.name,
                  pronouns: member.pronouns,
                  avatarAsset: AssetCatalog.avatar(member.id),
                  accent: accent,
                  hallucinating: hallucinatingThis,
                  compact: true,
                  // Spec §1: the OS bar carries no back arrow — the exit
                  // lives here, top-right of the masthead.
                  trailing: IconButton(
                    onPressed: () {
                      unawaited(ref.read(hapticsServiceProvider).closeThud());
                      Navigator.of(context).maybePop();
                    },
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(26, 4, 26, 44),
                  children: <Widget>[
                    // The line they would put on their own profile, before any
                    // of the facts.
                    if (member.tagline.isNotEmpty) ...<Widget>[
                      Text(
                        member.tagline,
                        style: AppTypography.scriptBody.copyWith(
                          fontSize: 24,
                          height: 1.28,
                          color: AppColors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],

                    // Who they are to *you* used to sit here as its own row;
                    // it is the CONNECTION data point now, and printing both
                    // would be the wall of text by another route.

                    // Role and age, written as a line rather than a row of
                    // small caps labels.
                    Text(
                      opening,
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 16,
                        height: 1.4,
                        color: accent,
                      ),
                    ),

                    // The wristband stays a margin note rather than a fourth
                    // data point: it is the one fact of the three that is not
                    // already a labelled row, and its colour is what Jessica's
                    // disappearance turns on. Last seen moved into the grid.
                    if (dossier.wristband.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 12),
                      _Margin(
                        icon: Icons.circle_outlined,
                        text: 'wristband ${dossier.wristband}',
                      ),
                    ],

                    // The trust the story has been keeping all along, said as a
                    // word rather than a stat.
                    if (dossier.trustWord.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 16),
                      _TrustLine(
                        word: dossier.trustWord,
                        value: dossier.trust ?? 0,
                        accent: accent,
                      ),
                    ],

                    const SizedBox(height: 18),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 20),

                    // The biography is gone. Three facts replace a paragraph:
                    // the wireframe's data points, and all three are already on
                    // file in the dossier — nothing new is invented for them.
                    const _SectionHeading(
                      heading: 'Data points',
                      kicker: 'on file',
                    ),
                    const SizedBox(height: 12),
                    _DataPoint(
                      label: 'status',
                      value: _statusFor(member, dossier),
                      icon: Icons.podcasts_rounded,
                      accent: accent,
                    ),
                    if (dossier.relation.isNotEmpty)
                      _DataPoint(
                        label: 'connection',
                        value: dossier.relation,
                        icon: Icons.link_rounded,
                        accent: accent,
                      ),
                    _DataPoint(
                      label: 'last seen',
                      value: hasLivePresence
                          ? (presence.online
                              ? 'online now'
                              : 'Last seen: ${presence.lastSeenLabel}')
                          : (dossier.lastSeen.isEmpty
                              ? 'no sighting on file'
                              : dossier.lastSeen),
                      icon: Icons.place_outlined,
                      accent: accent,
                    ),
                    const SizedBox(height: 6),

                    if (extras.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 18),
                      _FieldNotes(fields: extras, accent: accent),
                    ],

                    // What the player has actually learned about this person.
                    if (dossier.known.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 22),
                      _SectionHeading(
                        heading: 'What you know',
                        kicker: 'from the case file',
                      ),
                      const SizedBox(height: 12),
                      for (final KnownClue clue in dossier.known)
                        _ClueLine(clue: clue, accent: accent),
                    ],

                    // The one line the story has not given up yet.
                    if (dossier.secretPrompt.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 26),
                      _LockedLine(dossier: dossier, accent: accent),
                    ],

                    // Directly above the quote, which is where it was asked
                    // to sit: the pictures they sent, then the way they talk.
                    if (gallery.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 24),
                      _GalleryStrip(shots: gallery, accent: accent),
                    ],

                    if (member.voice != null && member.voice!.isNotEmpty) ...<Widget>[
                      const SizedBox(height: 30),
                      _SectionHeading(
                        heading: 'How they talk',
                        kicker: 'in their own words',
                      ),
                      const SizedBox(height: 12),
                      // The quote is theirs, so it is set in their colour and
                      // indented like a note in the margin.
                      Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Container(
                          padding: const EdgeInsets.only(left: 14),
                          decoration: BoxDecoration(
                            border: Border(
                              left: BorderSide(
                                color: accent.withValues(alpha: 0.55),
                                width: 1.4,
                              ),
                            ),
                          ),
                          child: Text(
                            member.voice!,
                            style: AppTypography.scriptBody.copyWith(
                              fontSize: 21,
                              height: 1.34,
                              color: accent,
                            ),
                          ),
                        ),
                      ),
                    ],

                    const SizedBox(height: 34),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.35),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'What is written here is what they told you.',
                      style: AppTypography.scriptCaption.copyWith(fontSize: 15),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
          ),
          ),
          // The hallucination vignette (§4): a red edge closing in while
          // this person's name splits and their portrait shakes.
          if (hallucinatingThis)
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.center,
                      radius: 0.95,
                      colors: <Color>[
                        Color(0x00000000),
                        Color(0x3DFF2B2B),
                      ],
                      stops: <double>[0.55, 1.0],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Whether the story has this person reachable, gone, or silent.
  ///
  /// Read from the state the game already keeps rather than a new field: the
  /// thread's own presence, and the one disappearance the story performs.
  /// Jessica is the case this has to get right — the page has to stop saying
  /// "online" once she is not.
  String _statusFor(CastMember member, CharacterDossier dossier) {
    final GameScreenState game = ref.read(gameStateProvider);
    // The story's own flag first: once Jessica has been framed in public, the
    // run has said she is gone and the page must not say "not replying".
    if (member.id == 'jessica' &&
        (game.save?.variables['jessica_framed_public'] as bool? ?? false)) {
      return 'gone — the run has her in custody';
    }
    final ChatThread? thread = game.thread('dm_${member.id}');
    if (thread == null) return 'no relay open';
    return switch (thread.onlineStatus) {
      ThreadStatus.online || ThreadStatus.typing => 'reachable',
      ThreadStatus.offline => 'not replying',
    };
  }

  /// `scientist, 27. Lab lead, contract hire. Based in Wing A, third bench.`
  ///
  /// The role arrives already capitalised (`Scientist`), so it is lowered to sit
  /// inside the sentence. Everything after the role is the pair of facts that
  /// used to be the RECORD table's first two rows.
  String _openingLine(CastMember member) {
    final StringBuffer line = StringBuffer();
    final String role = member.role.trim();
    line.write(role.isEmpty ? 'no role on file' : _lowerFirst(role));
    if (member.age != null) line.write(', ${member.age}');
    line.write('.');
    // Only the two fields folded in here; everything else is set as a margin
    // note below, so nothing is printed twice. Abigail's job used to appear
    // twice — hers is the role itself, so it is skipped here by value as well
    // as by label.
    final String roleText = member.role.trim().toLowerCase();
    for (final CastField field in member.fields) {
      final String label = field.label.toUpperCase();
      if (label != 'ROLE' && label != 'BASED') continue;
      if (field.value.trim().toLowerCase() == roleText) continue;
      line.write(' ${_endSentence(field.value)}');
    }
    return line.toString();
  }

  /// The fields beyond the two folded into the opening line.
  ///
  /// Kept as a separate list so the sentence and the margin notes cannot drift.
  List<CastField> _extras(CastMember member) {
    final String roleText = member.role.trim().toLowerCase();
    final List<CastField> out = <CastField>[];
    for (final CastField field in member.fields) {
      final String label = field.label.toUpperCase();
      if (label == 'ROLE' || label == 'BASED') continue;
      if (field.value.trim().toLowerCase() == roleText) continue;
      out.add(field);
    }
    return out;
  }

  String _lowerFirst(String value) =>
      value.isEmpty ? value : value[0].toLowerCase() + value.substring(1);

  String _endSentence(String value) {
    final String trimmed = value.trim();
    if (trimmed.isEmpty) return trimmed;
    const String ends = '.!?';
    return ends.contains(trimmed[trimmed.length - 1]) ? trimmed : '$trimmed.';
  }
}

/// One labelled fact: STATUS / CONNECTION / LAST SEEN.
///
/// A row rather than a paragraph. The three lines this replaces were prose
/// sentences that happened to contain facts; a label in small caps and a value
/// beside it is faster to read and does not pretend to be a voice.
class _DataPoint extends StatelessWidget {
  const _DataPoint({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Wide enough for "CONNECTION" at this tracking, and never allowed to
          // wrap: a label broken across two lines reads as a rendering fault.
          SizedBox(
            width: 104,
            child: Text(
              label.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.labelDim.copyWith(
                fontSize: 8.5,
                letterSpacing: 1.2,
                color: AppColors.textMuted,
              ),
            ),
          ),
          Icon(icon, size: 12, color: accent.withValues(alpha: 0.8)),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              value,
              style: AppTypography.scriptCaption.copyWith(
                fontSize: 16,
                height: 1.3,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The photographs this person has sent, as a horizontal strip.
///
/// Square, scrolled sideways, and a tap opens the same full-size viewer the
/// conversation uses — one viewer for attachments, so the picture in the
/// dossier and the picture in the thread are the same artefact rather than two
/// lookalikes. The sender's caption becomes the viewer's title.
class _GalleryStrip extends StatelessWidget {
  const _GalleryStrip({required this.shots, required this.accent});

  final List<GalleryShot> shots;
  final Color accent;

  static const double _side = 96;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        _SectionHeading(
          heading: 'What they sent',
          kicker: shots.length == 1 ? '1 photograph' : '${shots.length} photographs',
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: _side,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            // The page's own ListView is vertical, so this one is free to
            // scroll sideways without fighting it.
            padding: EdgeInsets.zero,
            itemCount: shots.length,
            separatorBuilder: (BuildContext context, int index) =>
                const SizedBox(width: 8),
            itemBuilder: (BuildContext context, int index) {
              final GalleryShot shot = shots[index];
              return GestureDetector(
                onTap: () => showMediaViewer(
                  context,
                  imagePath: shot.assetPath,
                  fileName: shot.fileName,
                  title: shot.caption.isEmpty ? 'Attachment' : shot.caption,
                  description:
                      shot.caption.isEmpty ? null : shot.caption,
                  tag: 'SENT',
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: SizedBox(
                    width: _side,
                    height: _side,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        Image.asset(
                          shot.assetPath,
                          fit: BoxFit.cover,
                          cacheWidth: (_side * 3).round(),
                          errorBuilder: (
                            BuildContext context,
                            Object error,
                            StackTrace? stack,
                          ) =>
                              ColoredBox(
                            color: AppColors.surfaceElevated,
                            child: Icon(
                              Icons.broken_image_outlined,
                              size: 18,
                              color: AppColors.textMuted,
                            ),
                          ),
                        ),
                        DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.16),
                              width: 0.8,
                            ),
                            borderRadius: BorderRadius.circular(6),
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: <Color>[
                                Colors.transparent,
                                Colors.black.withValues(alpha: 0.42),
                              ],
                            ),
                          ),
                        ),
                        // A hairline of their colour along the foot: the one
                        // cue that these are hers and not the case file's.
                        Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          child: Container(
                            height: 2,
                            color: accent.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (shots.isEmpty)
          Text(
            'nothing sent yet',
            style: AppTypography.scriptCaption.copyWith(fontSize: 15),
          ),
      ],
    );
  }
}

/// A small fact in the margin: "last seen …", "wristband …".
class _Margin extends StatelessWidget {
  const _Margin({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, size: 12, color: AppColors.textSecondary),
        const SizedBox(width: 6),
        // A Wrap child can still be wider than the narrowest phones; letting
        // the text shrink is what keeps a long "last seen" from overflowing.
        Flexible(
          child: Text(
            text,
            style: AppTypography.scriptCaption.copyWith(fontSize: 14),
          ),
        ),
      ],
    );
  }
}

/// The trust the story has been tracking, said as a word.
class _TrustLine extends StatelessWidget {
  const _TrustLine({
    required this.word,
    required this.value,
    required this.accent,
  });

  final String word;
  final int value;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    // -3 … +10 across the width. Subtle on purpose: a bar that screams is a
    // stat sheet, one that whispers is a hunch. The geometry lives on the
    // dossier so the word and the bar cannot drift apart.
    final double fill =
        CharacterDossier.trustFractionFor(value).clamp(0.0, 1.0);
    return Row(
      children: <Widget>[
        Text(
          'trust',
          style: AppTypography.scriptCaption.copyWith(fontSize: 13),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              return CustomPaint(
                size: Size(constraints.maxWidth, 6),
                painter: _TrustGradientPainter(fill),
              );
            },
          ),
        ),
        const SizedBox(width: 10),
        Text(
          word,
          style: AppTypography.scriptCaption.copyWith(
            fontSize: 15,
            color: accent,
          ),
        ),
      ],
    );
  }
}

/// One clue, as the case file holds it.
class _ClueLine extends StatelessWidget {
  const _ClueLine({required this.clue, required this.accent});

  final KnownClue clue;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: 5),
            child: Icon(Icons.adjust_rounded, size: 11, color: accent),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  clue.caseNumber == null
                      ? clue.title
                      : '${clue.title}  ·  evidence #${clue.caseNumber!.toString().padLeft(2, '0')}',
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 15,
                    color: accent,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  clue.detail,
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 15,
                    height: 1.35,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The one thing this person has not told you yet.
///
/// It opens when the script raises its flag. It is never sold: a line the player
/// needs in order to follow the story cannot be a product.
class _LockedLine extends StatelessWidget {
  const _LockedLine({required this.dossier, required this.accent});

  final CharacterDossier dossier;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final bool open = dossier.secretRevealed && dossier.secretText.isNotEmpty;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      decoration: BoxDecoration(
        color: AppColors.surfaceCard.withValues(alpha: 0.55),
        border: Border(
          left: BorderSide(
            color: (open ? accent : AppColors.divider).withValues(alpha: 0.8),
            width: 1.6,
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                open ? Icons.lock_open_rounded : Icons.lock_outline_rounded,
                size: 13,
                color: open ? accent : AppColors.textSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  open ? dossier.secretPrompt : dossier.secretPrompt,
                  style: AppTypography.scriptCaption.copyWith(
                    fontSize: 15,
                    color: open ? accent : AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            open
                ? dossier.secretText
                : 'still locked — the story has not reached this yet.',
            style: AppTypography.scriptBody.copyWith(
              fontSize: 17,
              height: 1.38,
              color: open ? AppColors.textPrimary : AppColors.textSecondary,
              fontStyle: open ? FontStyle.normal : FontStyle.italic,
            ),
          ),
        ],
      ),
    );
  }
}

/// The page for a character id the cast does not know.
///
/// It still has to look like the rest of the game — a player who taps a broken
/// thread should see a missing file, not a console error.
class _NoFile extends StatelessWidget {
  const _NoFile({required this.characterId});

  final String characterId;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          child: Column(
            children: <Widget>[
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: 'No file',
                  pronouns: '',
                  initials: '?',
                  trailing: IconButton(
                    onPressed: () => Navigator.of(context).maybePop(),
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(26, 4, 26, 44),
                  children: <Widget>[
                    Text(
                      'Nobody on the island answers to '
                      '"${characterId.replaceAll('_', ' ')}".',
                      style: AppTypography.scriptBody.copyWith(
                        fontSize: 22,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Container(
                      height: 1,
                      color: AppColors.divider.withValues(alpha: 0.5),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'Whoever this is, they were never in the group chat. '
                      'The thread may be older than the dossier.',
                      style: AppTypography.scriptBody.copyWith(fontSize: 18),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A short heading with a line of hand-written context above it.
class _SectionHeading extends StatelessWidget {
  const _SectionHeading({required this.heading, required this.kicker});

  final String heading;
  final String kicker;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(kicker, style: AppTypography.scriptCaption.copyWith(fontSize: 14)),
        const SizedBox(height: 2),
        Text(
          heading,
          style: AppTypography.scriptHeading.copyWith(fontSize: 24),
        ),
        const SizedBox(height: 6),
        Container(
          height: 1,
          color: AppColors.divider.withValues(alpha: 0.5),
        ),
      ],
    );
  }
}

/// THEN / NOW / anything else the cast file carries, as ruled margin lines.
class _FieldNotes extends StatelessWidget {
  const _FieldNotes({required this.fields, required this.accent});

  final List<CastField> fields;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final CastField field in fields)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                // The label sits in the margin, the way a note is annotated.
                SizedBox(
                  width: 74,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      field.label.toLowerCase(),
                      maxLines: 1,
                      style: AppTypography.scriptCaption.copyWith(
                        fontSize: 14,
                        color: accent.withValues(alpha: 0.85),
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    field.value,
                    style: AppTypography.scriptBody.copyWith(
                      fontSize: 18,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The trust meter's paint (spec §4): a horizontal red → yellow → green
/// gradient over the whole track at low alpha; the earned portion repaints
/// it at full strength, clipped at the fill. The word beside it still says
/// what the colour means — the bar never shows a number.
class _TrustGradientPainter extends CustomPainter {
  const _TrustGradientPainter(this.fill);

  final double fill;

  static const List<Color> _stops = <Color>[
    Color(0xFFE5484D),
    Color(0xFFE8B93E),
    Color(0xFF3FB96B),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final Rect track = Rect.fromLTWH(0, 0, size.width, size.height);
    final RRect rrect = RRect.fromRectAndRadius(
      track,
      const Radius.circular(3),
    );
    final Paint ghost = Paint()
      ..shader = LinearGradient(
        colors: _stops.map((Color c) => c.withValues(alpha: 0.16)).toList(),
      ).createShader(track);
    canvas.drawRRect(rrect, ghost);
    if (fill <= 0) return;
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(
      Rect.fromLTWH(0, 0, size.width * fill.clamp(0.0, 1.0), size.height),
      const Radius.circular(3),
    ));
    final Paint solid = Paint()
      ..shader = const LinearGradient(colors: _stops).createShader(track);
    canvas.drawRRect(rrect, solid);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_TrustGradientPainter old) => old.fill != fill;
}
