import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/constants/app_config.dart';
import '../../core/constants/cast_directory.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_typography.dart';
import '../../models/player_profile.dart';
import '../../providers/app_providers.dart';
import '../../providers/auth_store_provider.dart';
import '../../providers/game_state_provider.dart';
import '../../services/profile_photo.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dossier_header.dart';
import 'character_profile_screen.dart';

/// Screen — the player's own profile.
///
/// What a phone would show you about yourself: the photo you chose, the name the
/// script interpolates as `{player_name}`, the pronouns it resolves, and the
/// people you are talking to. Everything here is editable except the account.
///
/// Two deliberate choices:
///  * tapping the avatar edits, it does not sign out (sign-out lives behind an
///    explicit row at the bottom, with a confirmation);
///  * the photo is copied into app storage by [ProfilePhoto], so it survives the
///    OS clearing its picker cache.
class PlayerProfileScreen extends ConsumerStatefulWidget {
  const PlayerProfileScreen({super.key});

  @override
  ConsumerState<PlayerProfileScreen> createState() => _PlayerProfileScreenState();
}

class _PlayerProfileScreenState extends ConsumerState<PlayerProfileScreen> {
  late final TextEditingController _nameController;
  late final TextEditingController _bioController;
  late PlayerGender _gender;
  bool _busy = false;
  String? _note;
  bool _noteIsError = false;

  @override
  void initState() {
    super.initState();
    final PlayerProfile profile = ref.read(gameStateProvider.notifier).profile;
    _nameController = TextEditingController(
      text: profile.playerName == 'Player' ? '' : profile.playerName,
    );
    _bioController = TextEditingController(text: profile.bio);
    _gender = profile.gender;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _bioController.dispose();
    super.dispose();
  }

  PlayerProfile get _profile => ref.read(gameStateProvider.notifier).profile;

  Future<void> _save({PlayerProfile? override}) async {
    if (_busy) return;
    final PlayerProfile current = _profile;
    final String name = _nameController.text.trim();
    if ((override?.playerName ?? name).isEmpty) {
      setState(() {
        _noteIsError = true;
        _note = 'The crew has to call you something.';
      });
      return;
    }
    setState(() {
      _busy = true;
      _note = null;
    });
    final PlayerProfile next = (override ?? current).copyWith(
      playerName: override?.playerName ?? name,
      gender: override?.gender ?? _gender,
      bio: _bioController.text.trim(),
    );
    await ref.read(gameStateProvider.notifier).saveProfile(next);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _noteIsError = false;
      _note = override == null ? 'Profile saved.' : null;
    });
  }

  Future<void> _pickPhoto(ImageSource source) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _note = null;
    });
    try {
      final String? path = await ProfilePhoto.pick(source: source);
      if (path == null) {
        // Backing out of the picker is not a failure.
        if (mounted) setState(() => _busy = false);
        return;
      }
      await _save(override: _profile.copyWith(photoPath: path));
      if (!mounted) return;
      setState(() {
        _noteIsError = false;
        _note = 'Photo updated.';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _noteIsError = true;
        _note = 'Could not read that image: $error';
      });
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  Future<void> _removePhoto() async {
    final PlayerProfile current = _profile;
    if (current.photoPath == null) return;
    await ref.read(gameStateProvider.notifier).saveProfile(
          current.copyWith(clearPhoto: true, playerName: _nameController.text.trim().isEmpty
              ? current.playerName
              : _nameController.text.trim()),
        );
    if (!mounted) return;
    setState(() => _note = 'Photo removed.');
  }

  Future<void> _confirmSignOut() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        backgroundColor: AppColors.surfaceCard,
        title: Text('SIGN OUT?', style: AppTypography.label.copyWith(fontSize: 12)),
        content: Text(
          'Coins, the Multimedia Package and your saves stay on your Google '
          'account. Sign in again to pick them back up.',
          style: AppTypography.bodySmall.copyWith(height: 1.5, color: AppColors.textSecondary),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('STAY'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('SIGN OUT'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await ref.read(economyProvider.notifier).signOut();
    if (!mounted) return;
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    // Watch so a save from another screen (the store sheet's rename, a cloud
    // restore) is reflected here without a manual refresh.
    ref.watch(gameStateProvider.select((GameScreenState s) => s.save?.environmentTime));
    final PlayerProfile profile = _profile;
    final PlayerEconomyState economy = ref.watch(economyProvider);
    final AuthUserInfo? auth = ref.watch(authUserProvider).value;
    final bool hasPhoto = ProfilePhoto.exists(profile.photoPath);

    return Scaffold(
      backgroundColor: AppColors.bgVoid,
      body: OceanBackdrop(
        intensity: 0.4,
        child: SafeArea(
          bottom: false,
          child: Column(
            children: <Widget>[
              // The masthead replaces the old console header: band, avatar,
              // handwritten name. The account id lives here and nowhere else.
              SizedBox(
                width: double.infinity,
                child: DossierHeader(
                  name: profile.playerName.isEmpty ? 'Unnamed' : profile.playerName,
                  pronouns: profile.gender.pronounSummary,
                  photoFile: hasPhoto ? profile.photoPath : null,
                  initials: profile.playerName.isEmpty
                      ? '?'
                      : profile.playerName.substring(0, 1).toUpperCase(),
                  onAvatarTap: () => _openPickerSheet(context),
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
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 2, 20, 0),
                child: Row(
                  children: <Widget>[
                    Text(
                      'VAULT ID',
                      style: AppTypography.labelDim.copyWith(fontSize: 7.5),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        economy.isSignedIn
                            ? (auth?.email?.isNotEmpty == true
                                ? auth!.email!
                                : 'GOOGLE ACCOUNT LINKED')
                            : 'NOT SIGNED IN',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.monoCaption.copyWith(
                          fontSize: 8,
                          letterSpacing: 0.6,
                          color: economy.isSignedIn
                              ? AppColors.textMuted
                              : AppColors.accentPremium,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              // The masthead is fixed; only the dossier below it scrolls.
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(18, 12, 18, 40),
                  children: <Widget>[
                    _IdentityCard(
                      profile: profile,
                      hasPhoto: hasPhoto,
                      busy: _busy,
                      onCamera: () => _pickPhoto(ImageSource.camera),
                      onGallery: () => _pickPhoto(ImageSource.gallery),
                      onRemove: hasPhoto ? _removePhoto : null,
                    ),
                    const SizedBox(height: 20),
                    RuleLabel('CALL SIGN'),
                    const SizedBox(height: 8),
                    SlatePanel(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          TextField(
                            controller: _nameController,
                            textCapitalization: TextCapitalization.words,
                            style: AppTypography.body.copyWith(
                              fontSize: 15,
                              color: AppColors.textPrimary,
                            ),
                            decoration: _fieldDecoration('FIRST NAME THE CREW USES'),
                          ),
                          const SizedBox(height: 14),
                          Text('THEY / THEM / THEIR', style: AppTypography.labelDim.copyWith(fontSize: 8)),
                          const SizedBox(height: 8),
                          Row(
                            children: <Widget>[
                              for (final PlayerGender gender in PlayerGender.values)
                                Expanded(
                                  child: Padding(
                                    padding: const EdgeInsets.only(right: 8),
                                    child: _GenderChip(
                                      label: gender.label,
                                      hint: gender.pronounSummary,
                                      selected: _gender == gender,
                                      onTap: () => setState(() => _gender = gender),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 16),
                          Text('ONE LINE ABOUT YOU', style: AppTypography.labelDim.copyWith(fontSize: 8)),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _bioController,
                            maxLength: 120,
                            maxLines: 3,
                            style: AppTypography.body.copyWith(
                              fontSize: 14,
                              height: 1.45,
                              color: AppColors.textPrimary,
                            ),
                            decoration: _fieldDecoration('Optional. Shown on this screen only.'),
                          ),
                          const SizedBox(height: 4),
                          Row(
                            children: <Widget>[
                              Expanded(
                                child: ConsoleButton(
                                  label: 'Save profile',
                                  icon: Icons.save_outlined,
                                  height: 44,
                                  busy: _busy,
                                  onPressed: () => _save(),
                                ),
                              ),
                            ],
                          ),
                          if (_note != null) ...<Widget>[
                            const SizedBox(height: 10),
                            Text(
                              _note!.toUpperCase(),
                              style: AppTypography.labelDim.copyWith(
                                fontSize: 8,
                                color: _noteIsError ? AppColors.accentCrimson : AppColors.accentSuccess,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    RuleLabel('ACCOUNT'),
                    const SizedBox(height: 8),
                    SlatePanel(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        children: <Widget>[
                          // The account id is deliberately absent here: it is
                          // printed once, under the player's name, and nowhere
                          // else in the app.
                          _InfoRow(label: 'COINS', value: '${economy.coins}'),
                          const SizedBox(height: 10),
                          _InfoRow(
                            label: 'MULTIMEDIA PACK',
                            value: economy.multimediaUnlocked ? 'OWNED' : 'LOCKED',
                            valueColor: economy.multimediaUnlocked
                                ? AppColors.accentSuccess
                                : AppColors.textMuted,
                          ),
                          if (economy.isSignedIn) ...<Widget>[
                            const SizedBox(height: 14),
                            GhostButton(
                              label: 'Sign out',
                              icon: Icons.logout_rounded,
                              height: 42,
                              onPressed: _confirmSignOut,
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    RuleLabel('THE PEOPLE IN THIS STORY'),
                    const SizedBox(height: 8),
                    ...CastDirectory.island.map(
                      (member) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _CastRow(
                          memberId: member.id,
                          name: member.name,
                          role: member.role,
                          tagline: member.tagline,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Dossiers reflect what the crew has told you. They change '
                      'as the episode does.',
                      style: AppTypography.bodySmall.copyWith(
                        fontSize: 11,
                        height: 1.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 18),
                    Center(
                      child: Text(
                        '${AppConfig.studioName.toUpperCase()}  •  v${AppConfig.version}',
                        style: AppTypography.labelDim.copyWith(fontSize: 7.5, letterSpacing: 2.4),
                      ),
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

  /// The masthead portrait is the edit affordance, so the sheet opener has to
  /// be reachable from the screen state as well as from `_IdentityCard`.
  void _openPickerSheet(BuildContext context) {
    _IdentityCard.openPicker(
      context,
      onCamera: () => _pickPhoto(ImageSource.camera),
      onGallery: () => _pickPhoto(ImageSource.gallery),
      onRemove: ProfilePhoto.exists(_profile.photoPath) ? _removePhoto : null,
    );
  }

  InputDecoration _fieldDecoration(String hint) => InputDecoration(
        isDense: true,
        counterStyle: AppTypography.labelDim.copyWith(fontSize: 7),
        hintText: hint,
        hintStyle: AppTypography.labelDim.copyWith(fontSize: 8.5),
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2),
          borderSide: const BorderSide(color: AppColors.divider, width: 0.7),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(2),
          borderSide: const BorderSide(color: AppColors.divider, width: 0.7),
        ),
      );
}

/// Portrait controls. The masthead owns the picture and the tap target; this
/// panel carries the explicit add / change / remove actions so nothing depends
/// on the player guessing that the disc is a button.
class _IdentityCard extends StatelessWidget {
  const _IdentityCard({
    required this.profile,
    required this.hasPhoto,
    required this.busy,
    required this.onCamera,
    required this.onGallery,
    required this.onRemove,
  });

  final PlayerProfile profile;
  final bool hasPhoto;
  final bool busy;
  final VoidCallback onCamera;
  final VoidCallback onGallery;
  final VoidCallback? onRemove;

  static void openPicker(
    BuildContext context, {
    required VoidCallback onCamera,
    required VoidCallback onGallery,
    required VoidCallback? onRemove,
  }) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppColors.surfacePhone,
      builder: (BuildContext context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined, color: AppColors.accentTide),
              title: Text('TAKE A PHOTO', style: AppTypography.label.copyWith(fontSize: 10)),
              onTap: () {
                Navigator.of(context).pop();
                onCamera();
              },
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined, color: AppColors.accentTide),
              title: Text('CHOOSE FROM GALLERY', style: AppTypography.label.copyWith(fontSize: 10)),
              onTap: () {
                Navigator.of(context).pop();
                onGallery();
              },
            ),
            if (onRemove != null)
              ListTile(
                leading: const Icon(Icons.delete_outline, color: AppColors.accentCrimson),
                title: Text(
                  'REMOVE PHOTO',
                  style: AppTypography.label.copyWith(
                    fontSize: 10,
                    color: AppColors.accentCrimson,
                  ),
                ),
                onTap: () {
                  Navigator.of(context).pop();
                  onRemove!();
                },
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SlatePanel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      accentEdge: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'PORTRAIT',
            style: AppTypography.labelDim.copyWith(fontSize: 7.5),
          ),
          const SizedBox(height: 10),
          Row(
            children: <Widget>[
              Expanded(
                child: GhostButton(
                  label: hasPhoto ? 'Change photo' : 'Add a photo',
                  icon: Icons.photo_camera_outlined,
                  height: 42,
                  onPressed: busy
                      ? null
                      : () => openPicker(
                            context,
                            onCamera: onCamera,
                            onGallery: onGallery,
                            onRemove: onRemove,
                          ),
                ),
              ),
              if (onRemove != null) ...<Widget>[
                const SizedBox(width: 10),
                GhostButton(
                  label: 'Remove',
                  icon: Icons.delete_outline_rounded,
                  height: 42,
                  onPressed: busy ? null : onRemove,
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          Text(
            profile.bio.isEmpty
                ? 'You are the one on the other end of every thread. Tap the portrait on your dossier to change it.'
                : profile.bio,
            style: AppTypography.bodySmall.copyWith(
              fontSize: 12,
              height: 1.5,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _GenderChip extends StatelessWidget {
  const _GenderChip({
    required this.label,
    required this.hint,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final String hint;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 120),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        decoration: BoxDecoration(
          color: selected
              ? AppColors.accentTide.withValues(alpha: 0.12)
              : Colors.transparent,
          border: Border.all(
            color: selected
                ? AppColors.accentTide.withValues(alpha: 0.7)
                : AppColors.divider,
            width: 0.8,
          ),
          borderRadius: BorderRadius.circular(2),
        ),
        child: Column(
          children: <Widget>[
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                label.toUpperCase(),
                style: AppTypography.label.copyWith(
                  fontSize: 9,
                  color: selected ? AppColors.accentTide : AppColors.textSecondary,
                ),
              ),
            ),
            const SizedBox(height: 4),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                hint,
                style: AppTypography.labelDim.copyWith(fontSize: 7),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) => Row(
        children: <Widget>[
          Text(label, style: AppTypography.labelDim.copyWith(fontSize: 8)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              value,
              textAlign: TextAlign.right,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.bodySmall.copyWith(
                fontSize: 11.5,
                color: valueColor ?? AppColors.textPrimary,
              ),
            ),
          ),
        ],
      );
}

class _CastRow extends StatelessWidget {
  const _CastRow({
    required this.memberId,
    required this.name,
    required this.role,
    required this.tagline,
  });

  final String memberId;
  final String name;
  final String role;
  final String tagline;

  @override
  Widget build(BuildContext context) {
    return SlatePanel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (BuildContext _) => CharacterProfileScreen(characterId: memberId),
        ),
      ),
      child: Row(
        children: <Widget>[
          CharacterAvatar(
            assetPath: 'avatar_$memberId.png',
            size: 40,
            label: name,
            accent: AppColors.forCharacter(memberId),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Flexible(
                      child: Text(
                        name.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.label.copyWith(
                          fontSize: 10.5,
                          color: AppColors.forCharacter(memberId),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        role.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppTypography.labelDim.copyWith(fontSize: 7.5),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  tagline,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTypography.bodySmall.copyWith(
                    fontSize: 11.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.textMuted),
        ],
      ),
    );
  }
}
