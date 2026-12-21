import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/store_skus.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../core/util/report.dart';
import '../../models/player_profile.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../services/account_deletion.dart';
import '../../services/profile_photo.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';
import '../widgets/ntb_status_bar.dart';
import '../widgets/store_modal_sheet.dart';

/// The player's own dossier.
///
/// Deliberately *not* a settings form. It reads as the page a person would keep
/// about themselves: a portrait, the name the crew calls them, one line about
/// who they are, and the notes they are keeping on the case. There are no
/// panels or cards — the mockup's design is a band with writing on the page
/// underneath it, and boxed sections fought that.
///
/// What is editable: portrait, name, pronouns, the one-line bio, and the notes.
/// What is not: the account. The Google id appears here, once, as a short
/// reference — never as an address, and nowhere else in the app.
class PlayerProfileScreen extends ConsumerStatefulWidget {
  const PlayerProfileScreen({super.key});

  @override
  ConsumerState<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends ConsumerState<PlayerProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _bioController;
  late final TextEditingController _notesController;
  late PlayerGender _gender;
  bool _busy = false;

  /// Bumped on every successful save. Two jobs: it forces the masthead to evict
  /// the decoded file (so a re-picked photo appears at once) and it lets the
  /// page rebuild even while a text field has focus.
  int _revision = 0;

  /// Text is written 400 ms after typing stops. Every keystroke writing to
  /// prefs *and* Firestore is both janky and wasteful.
  Timer? _saveDebounce;

  @override
  void initState() {
    super.initState();
    final PlayerProfile profile = ref.read(gameStateProvider).profile;
    _nameController = TextEditingController(
      text: profile.playerName == 'Player' ? '' : profile.playerName,
    );
    _bioController = TextEditingController(text: profile.bio);
    _notesController = TextEditingController(text: profile.notes);
    _gender = profile.gender;
  }

  @override
  void dispose() {
    _saveDebounce?.cancel();
    _nameController.dispose();
    _bioController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  PlayerProfile get _profile => ref.read(gameStateProvider).profile;

  /// Text edits only. Deliberately does *not* round-trip a whole profile
  /// snapshot: that would carry a stale photo path and could discard the file
  /// a pick had just written.
  void _persist() {
    _saveDebounce?.cancel();
    _saveDebounce = Timer(const Duration(milliseconds: 400), _flush);
  }

  Future<void> _flush() async {
    if (!mounted) return;
    // The name is locked once chosen, so a locked profile only flushes the
    // fields that are still editable.
    final bool nameOpen = !_profile.hasChosenName;
    final String name = _nameController.text.trim();
    await ref.read(gameStateProvider.notifier).updateProfileText(
          playerName: nameOpen && name.isNotEmpty ? name : null,
          gender: _gender,
          bio: _bioController.text.trim(),
          notes: _notesController.text,
        );
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final String? path = await ProfilePhoto.pick(source: source);
      if (path == null) return; // backed out, not an error
      // Persist the path *and* drop the previous file, so the disc shows the
      // new picture on the next frame.
      await ref
          .read(gameStateProvider.notifier)
          .saveProfile(_profile.copyWith(photoPath: path));
      if (mounted) setState(() => _revision++);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppColors.surfaceCard,
          content: Text(
            Report.fault(
              'PlayerProfileScreen.photo',
              error,
              playerMessage: 'That image could not be read. Try a different '
                  'photo.',
            ),
            style: AppTypography.bodySmall,
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _removePhoto() async {
    await ref
        .read(gameStateProvider.notifier)
        .saveProfile(_profile.copyWith(clearPhoto: true));
    if (mounted) setState(() => _revision++);
  }

  void _openPhotoSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfacePhone,
      // Square, like the choice sheet: nothing in the game is a rounded card.
      shape: const RoundedRectangleBorder(),
      builder: (BuildContext sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 0, 22, 6),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'your face',
                  style: AppTypography.scriptCaption.copyWith(fontSize: 15),
                ),
              ),
            ),
            _SheetRow(
              icon: Icons.photo_camera_outlined,
              label: 'Take a photo',
              color: AppColors.accentTide,
              onTap: () {
                Navigator.of(sheet).pop();
                _pickPhoto(ImageSource.camera);
              },
            ),
            _SheetRow(
              icon: Icons.photo_library_outlined,
              label: 'Choose from gallery',
              color: AppColors.accentTide,
              onTap: () {
                Navigator.of(sheet).pop();
                _pickPhoto(ImageSource.gallery);
              },
            ),
            if (ProfilePhoto.exists(_profile.photoPath))
              _SheetRow(
                icon: Icons.delete_outline_rounded,
                label: 'Remove photo',
                color: AppColors.accentCrimson,
                onTap: () {
                  Navigator.of(sheet).pop();
                  _removePhoto();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  /// Leaving the page must not lose whatever the debounce is still holding,
  /// so the pending write is issued here while the controllers are still alive.
  void _close() {
    if (_saveDebounce?.isActive ?? false) {
      _saveDebounce!.cancel();
      unawaited(_flush());
    }
    Navigator.of(context).maybePop();
  }

  Future<void> _confirmSignOut() async {
    if (_busy) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        backgroundColor: AppColors.surfacePhone,
        shape: const RoundedRectangleBorder(),
        title: Text(
          'Sign out?',
          style: AppTypography.scriptHeading.copyWith(fontSize: 24),
        ),
        content: Text(
          StoreSkus.paidEconomyEnabled
              ? 'Coins, the Multimedia Package and your saves stay on your Google '
                  'account. Sign in again to pick them back up.'
              : 'Your profile and cloud saves stay on your Google account. Sign in '
                  'again to pick them back up; premium story content is included.',
          style: AppTypography.scriptBody.copyWith(fontSize: 19),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(
              'stay',
              style: AppTypography.scriptBody.copyWith(
                fontSize: 19,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(
              'sign out',
              style: AppTypography.scriptBody.copyWith(
                fontSize: 19,
                color: AppColors.accentCrimson,
              ),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted || _busy) return;
    if (_saveDebounce?.isActive ?? false) {
      _saveDebounce!.cancel();
      try {
        await _flush();
      } catch (error) {
        Report.log('PlayerProfileScreen.signOutSave: $error');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Your changes could not be saved. Stay signed in and try again.')),
          );
        }
        return;
      }
    }
    if (!mounted) return;
    final bool signedOut =
        await ref.read(economyProvider.notifier).signOut();
    if (!mounted) return;
    if (!signedOut) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Another account action is in progress. Try again shortly.'),
        ),
      );
      return;
    }
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  /// Deletes the account.
  ///
  /// Two gates, because this cannot be undone and removes account data (and any
  /// legacy purchase records): a dialog that says exactly what is lost, then a
  /// typed word. A second "are
  /// you sure" button is the kind of thing people tap through; typing is not.
  ///
  /// The order is remote-then-local (see [GameStore.deleteAccount]), so a
  /// network failure leaves the player's game exactly as it was and the dialog
  /// says so rather than showing a success the server never confirmed.
  Future<void> _confirmDeleteAccount() async {
    if (_busy) return;
    setState(() => _busy = true);
    bool deleted = false;
    try {
      final bool? typed = await showDialog<bool>(
        context: context,
        builder: (BuildContext dialog) => const _DeleteAccountDialog(),
      );
      if (typed != true || !mounted) return;

      // Cancel the debounce rather than flushing it: the write would target an
      // account that is about to stop existing.
      _saveDebounce?.cancel();

      await ref.read(economyProvider.notifier).deleteAccount();
      deleted = true;
      if (!mounted) return;
      // Root, not the previous route: the dossier belongs to an account that is
      // gone, and every screen behind it is showing that account's story.
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    } on AccountDeletionException catch (error) {
      Report.log('deleteAccount: ${error.message}');
      if (mounted) await _showDeleteFailed(error.message);
    } catch (error) {
      Report.log('deleteAccount: $error');
      if (mounted) {
        await _showDeleteFailed(
          'The account was not deleted. Check your connection and try again.',
        );
      }
    } finally {
      // On success the screen is already gone, so only reset after a failure —
      // otherwise the button stays dead behind the popped route.
      if (mounted && !deleted) setState(() => _busy = false);
    }
  }

  Future<void> _showDeleteFailed(String message) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialog) => AlertDialog(
        backgroundColor: AppColors.surfacePhone,
        shape: const RoundedRectangleBorder(),
        title: Text(
          'Deletion not completed',
          style: AppTypography.scriptHeading.copyWith(fontSize: 24),
        ),
        content: Text(
          message,
          style: AppTypography.scriptBody.copyWith(fontSize: 19),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(
              'close',
              style: AppTypography.scriptBody.copyWith(
                fontSize: 19,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }

  String _multimediaStatus(PlayerEconomyState economy) {
    if (!StoreSkus.paidEconomyEnabled) return 'included';
    return economy.multimediaUnlocked ? 'owned' : 'locked';
  }

  @override
  Widget build(BuildContext context) {
    // Watch the state object so a save from elsewhere is reflected here.
    final GameScreenState game = ref.watch(gameStateProvider);
    final PlayerProfile profile = game.profile;
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final AuthUserInfo? auth = ref.watch(authUserProvider).value;
    final bool hasPhoto = ProfilePhoto.exists(profile.photoPath);

    return PopScope(
      // A hardware back press bypasses `_close`, so flush the pending write as
      // the route is popped rather than trusting the debounce to have fired.
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) return;
        if (_saveDebounce?.isActive ?? false) {
          _saveDebounce!.cancel();
          unawaited(_flush());
        }
      },
      child: Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              // The game's status bar, as on every other page.
              NtbStatusBar(
                game: ref.watch(gameStateProvider),
                coins: ref.watch(economyProvider).coins,
                onStore: () => showStoreModalSheet(
                  context,
                  focusMultimedia: !ref.read(economyProvider).multimediaUnlocked,
                ),
                onClose: _close,
              ),
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: profile.playerName.isEmpty ? 'Unnamed' : profile.playerName,
                  pronouns: profile.gender.shortPronouns,
                  photoFile: hasPhoto ? profile.photoPath : null,
                  avatarCacheKey: '${profile.photoPath}-$_revision',
                  initials: profile.playerName.isEmpty
                      ? '?'
                      : profile.playerName.substring(0, 1).toUpperCase(),
                  onAvatarTap: _openPhotoSheet,
                  compact: true,
                  // The status bar above carries the back arrow; the page does
                  // not need a second way out.
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(26, 6, 26, 44),
                  children: <Widget>[
                    Text(
                      _accountReference(economy, auth),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.scriptCaption.copyWith(fontSize: 15),
                    ),
                    const SizedBox(height: 26),

                    _ScriptLabel('Name the crew calls you'),
                    if (profile.hasChosenName)
                      // Fixed once chosen: every line of dialogue interpolates
                      // this name, so allowing a rename would rewrite history the
                      // characters have already spoken.
                      _LockedName(name: profile.playerName)
                    else
                      _UnderlinedField(
                        controller: _nameController,
                        hint: 'Your name',
                        onChanged: (_) => _persist(),
                      ),
                    const SizedBox(height: 22),

                    _ScriptLabel('Pronouns'),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 18,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final PlayerGender gender in PlayerGender.values)
                          _PronounLink(
                            label: gender.shortPronouns,
                            selected: _gender == gender,
                            onTap: () {
                              setState(() => _gender = gender);
                              _persist();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),

                    _ScriptLabel('One line about you'),
                    _UnderlinedField(
                      controller: _bioController,
                      hint: 'Something true',
                      maxLines: 2,
                      onChanged: (_) => _persist(),
                    ),
                    const SizedBox(height: 30),

                    // The fun part: the player's own case notes, in their own
                    // hand, with a few starts for a blank page.
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: <Widget>[
                        Text('Notes', style: AppTypography.scriptHeading),
                        const SizedBox(width: 10),
                        // Flexible, because this pair overflows as soon as the
                        // caption is long or the text scale is up.
                        Flexible(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 5),
                            child: Text(
                              'only you can read this',
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: AppTypography.scriptCaption.copyWith(fontSize: 14),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Container(height: 1, color: AppColors.divider.withValues(alpha: 0.5)),
                    const SizedBox(height: 12),
                    _UnderlinedField(
                      controller: _notesController,
                      hint: 'What are you not saying out loud?',
                      maxLines: 8,
                      onChanged: (_) => _persist(),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: <Widget>[
                        for (final String prompt in const <String>[
                          'Who do I not believe?',
                          'The detail that does not add up',
                          'What I owe',
                          'What I am not telling them',
                        ])
                          _NotesPrompt(
                            text: prompt,
                            onTap: () {
                              final String current = _notesController.text;
                              final String addition =
                                  '${current.trimRight().isEmpty ? '' : '\n\n'}$prompt\n';
                              _notesController.text = addition;
                              _notesController.selection =
                                  TextSelection.collapsed(offset: addition.length);
                              _persist();
                            },
                          ),
                      ],
                    ),
                    const SizedBox(height: 30),

                    // Sound. Two switches rather than one, because the music and
                    // the typing blips were being asked about separately: a
                    // player who wants the score still wants the keyboard gone.
                    Text('Sound', style: AppTypography.scriptHeading),
                    const SizedBox(height: 2),
                    Text(
                      'saved on this phone, not in your save',
                      style: AppTypography.scriptCaption.copyWith(fontSize: 14),
                    ),
                    const SizedBox(height: 2),
                    Container(height: 1, color: AppColors.divider.withValues(alpha: 0.5)),
                    _SoundSwitch(
                      label: 'Key and text sounds',
                      detail: 'the typing blips and scene effects',
                      value: !game.sfxMuted,
                      onChanged: (bool on) => ref
                          .read(gameStateProvider.notifier)
                          .setSoundEnabled(sfx: on),
                    ),
                    _SoundSwitch(
                      label: 'Music',
                      detail: 'the score and the ambient bed',
                      value: !game.musicMuted,
                      onChanged: (bool on) => ref
                          .read(gameStateProvider.notifier)
                          .setSoundEnabled(music: on),
                    ),
                    const SizedBox(height: 30),

                    // Quiet, plain account controls — no panel.
                    Center(
                      child: Text(
                        '${economy.coins} coins  ·  Multimedia '
                        '${_multimediaStatus(economy)}',
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        style: AppTypography.scriptCaption.copyWith(fontSize: 15),
                      ),
                    ),
                    if (economy.isSignedIn) ...<Widget>[
                      const SizedBox(height: 6),
                      Center(
                        child: TextButton(
                          onPressed: _busy ? null : _confirmSignOut,
                          child: Text(
                            'Sign out',
                            style: AppTypography.scriptCaption.copyWith(
                              fontSize: 16,
                              color: AppColors.textMuted,
                              decoration: TextDecoration.underline,
                              decorationColor: AppColors.divider,
                            ),
                          ),
                        ),
                      ),
                      // Inside the signed-in block above: there is always an
                      // account here to delete.
                      Center(
                        child: TextButton(
                          onPressed: _busy ? null : _confirmDeleteAccount,
                          child: Text(
                            'Delete my account',
                            style: AppTypography.scriptCaption.copyWith(
                              fontSize: 15,
                              color: AppColors.textMuted,
                              decoration: TextDecoration.underline,
                              decorationColor: AppColors.divider,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Center(
                      child: Text(
                        '${AppConfig.studioName}  ·  v${AppConfig.version}',
                        style: AppTypography.scriptCaption.copyWith(fontSize: 13),
                      ),
                    ),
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
}

/// A short, non-identifying handle for the signed-in account: `ID 4F2C-91A`.
///
/// The Google address is never printed anywhere in the game — a player showing
/// someone their phone should not leak the account, and the mockup's mock
/// address was only ever a placeholder.
String _accountReference(PlayerEconomyState economy, AuthUserInfo? auth) {
  if (!economy.isSignedIn) return 'no ID yet';
  final String id = auth?.uid ?? '';
  if (id.isEmpty) return 'ID pending';
  final String compact =
      id.replaceAll(RegExp('[^A-Za-z0-9]'), '').toUpperCase();
  if (compact.length < 8) return 'ID $compact';
  final String tail = compact.substring(compact.length - 8);
  return 'ID ${tail.substring(0, 4)}-${tail.substring(4)}';
}

/// One labelled switch, in the profile page's own hand: no Material panel, just
/// a rule, a label and a track that reads at a glance.
class _SoundSwitch extends StatelessWidget {
  const _SoundSwitch({
    required this.label,
    required this.detail,
    required this.value,
    required this.onChanged,
  });

  final String label;
  final String detail;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: () => onChanged(!value),
      splashColor: Colors.transparent,
      highlightColor: Colors.transparent,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    style: AppTypography.scriptBody.copyWith(fontSize: 19),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    detail,
                    style: AppTypography.scriptCaption.copyWith(fontSize: 14),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            // `Switch` is the control players already know how to work, and it
            // reports its own state to a screen reader without extra wiring.
            Switch(
              value: value,
              onChanged: onChanged,
              activeColor: AppColors.accentTide,
              trackColor: WidgetStateProperty.resolveWith<Color?>(
                (Set<WidgetState> states) => states.contains(WidgetState.selected)
                    ? AppColors.accentTide.withValues(alpha: 0.35)
                    : AppColors.surfaceCard,
              ),
              thumbColor: WidgetStateProperty.resolveWith<Color?>(
                (Set<WidgetState> states) => states.contains(WidgetState.selected)
                    ? AppColors.accentTide
                    : AppColors.textMuted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScriptLabel extends StatelessWidget {
  const _ScriptLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: AppTypography.scriptCaption.copyWith(fontSize: 16),
      );
}

/// A ruled line, not a text box: the writing sits on the page.
class _UnderlinedField extends StatelessWidget {
  const _UnderlinedField({
    required this.controller,
    required this.hint,
    required this.onChanged,
    this.maxLines = 1,
  });

  final TextEditingController controller;
  final String hint;
  final ValueChanged<String> onChanged;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      onChanged: onChanged,
      maxLines: maxLines,
      minLines: maxLines,
      cursorColor: AppColors.accentTide,
      cursorWidth: 1.4,
      style: AppTypography.scriptInput,
      decoration: InputDecoration(
        isDense: true,
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        hintText: hint,
        hintStyle: AppTypography.scriptInput.copyWith(
          color: AppColors.textMuted.withValues(alpha: 0.55),
        ),
        enabledBorder: UnderlineInputBorder(
          borderSide: BorderSide(
            color: AppColors.divider.withValues(alpha: 0.7),
            width: 0.8,
          ),
        ),
        focusedBorder: const UnderlineInputBorder(
          borderSide: BorderSide(color: AppColors.accentTide, width: 1),
        ),
        border: const UnderlineInputBorder(),
      ),
    );
  }
}

/// The chosen name, written but no longer editable.
///
/// A padlock and the name, on the same ruled line as the input it replaces, so
/// the page reads the same — the writing simply stops being a field.
class _LockedName extends StatelessWidget {
  const _LockedName({required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: AppColors.divider.withValues(alpha: 0.7),
            width: 0.8,
          ),
        ),
      ),
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.scriptInput.copyWith(
                color: AppColors.textPrimary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Icon(
            Icons.lock_outline_rounded,
            size: 15,
            color: AppColors.textMuted.withValues(alpha: 0.8),
          ),
        ],
      ),
    );
  }
}

class _PronounLink extends StatelessWidget {
  const _PronounLink({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: Container(
        padding: const EdgeInsets.only(bottom: 3),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(
              color: selected ? AppColors.accentTide : Colors.transparent,
              width: 1.6,
            ),
          ),
        ),
        child: Text(
          label,
          style: AppTypography.scriptCaption.copyWith(
            fontSize: 19,
            color: selected ? AppColors.accentTide : AppColors.textMuted,
          ),
        ),
      ),
    );
  }
}

class _NotesPrompt extends StatelessWidget {
  const _NotesPrompt({required this.text, required this.onTap});

  final String text;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          border: Border.all(
            color: AppColors.divider.withValues(alpha: 0.6),
            width: 0.7,
          ),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.add_rounded, size: 13, color: AppColors.textMuted),
            const SizedBox(width: 4),
            // Loose fit inside the wrap's width: a long prompt shortens
            // instead of overflowing the chip.
            Flexible(
              child: Text(
                text,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: AppTypography.scriptCaption.copyWith(fontSize: 14),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SheetRow extends StatelessWidget {
  const _SheetRow({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(
        label,
        style: AppTypography.scriptBody.copyWith(fontSize: 20, color: color),
      ),
      onTap: onTap,
    );
  }
}

/// The last gate before an account is deleted.
///
/// Everything this app sells is a coin balance or an unlock, and both live on
/// the account — so the dialog has to name them out loud rather than saying
/// "your data". The typed word is deliberate: a destructive action behind a
/// single tap gets tapped by accident, and there is no undo here.
class _DeleteAccountDialog extends StatefulWidget {
  const _DeleteAccountDialog({super.key});

  @override
  State<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<_DeleteAccountDialog> {
  /// Lower-case on purpose: the check is case-insensitive, so nobody fails it
  /// because their keyboard capitalised the first letter.
  static const String _word = 'delete';

  final TextEditingController _controller = TextEditingController();
  bool _understood = false;

  bool get _canDelete => _understood && _controller.text.trim().toLowerCase() == _word;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: AppColors.surfacePhone,
      shape: const RoundedRectangleBorder(),
      title: Text(
        'Delete this account?',
        style: AppTypography.scriptHeading.copyWith(fontSize: 24),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Everything on this account is erased, on the phone and on the '
              'server:',
              style: AppTypography.scriptBody.copyWith(fontSize: 18),
            ),
            const SizedBox(height: 10),
            for (final String line in const <String>[
              'any legacy coin balance or package entitlement',
              'your saves, so every episode starts again',
              'the conversations you have opened',
              'your dossier and the portrait on it',
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  '·  $line',
                  style: AppTypography.scriptBody.copyWith(
                    fontSize: 17,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            const SizedBox(height: 12),
            Text(
              'This account deletion does not request a refund from Google Play. '
              'For refund questions, contact Google Play support.',
              style: AppTypography.scriptCaption.copyWith(fontSize: 15),
            ),
            const SizedBox(height: 14),
            // Unticking this is possible on purpose: the point is that the
            // person read the list, not that they navigated a checkbox.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Checkbox(
                  value: _understood,
                  onChanged: (bool? value) =>
                      setState(() => _understood = value ?? false),
                  side: const BorderSide(color: AppColors.divider),
                  activeColor: AppColors.accentCrimson,
                  visualDensity: VisualDensity.compact,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      'I understand this deletes my progress and cannot be '
                      'undone.',
                      style: AppTypography.scriptBody.copyWith(fontSize: 16),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _controller,
              onChanged: (_) => setState(() {}),
              autocorrect: false,
              enableSuggestions: false,
              textCapitalization: TextCapitalization.none,
              style: AppTypography.scriptBody.copyWith(fontSize: 18),
              decoration: InputDecoration(
                hintText: 'Type "$_word" to confirm',
                hintStyle: AppTypography.scriptCaption.copyWith(fontSize: 16),
                enabledBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColors.divider),
                ),
                focusedBorder: const UnderlineInputBorder(
                  borderSide: BorderSide(color: AppColors.accentCrimson),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(
            'keep it',
            style: AppTypography.scriptBody.copyWith(
              fontSize: 19,
              color: AppColors.textSecondary,
            ),
          ),
        ),
        TextButton(
          onPressed: _canDelete ? () => Navigator.of(context).pop(true) : null,
          child: Text(
            'delete everything',
            style: AppTypography.scriptBody.copyWith(
              fontSize: 19,
              color: _canDelete
                  ? AppColors.accentCrimson
                  : AppColors.textMuted.withValues(alpha: 0.5),
            ),
          ),
        ),
      ],
    );
  }
}
