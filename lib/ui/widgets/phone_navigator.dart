import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/player_note.dart';
import '../../providers/phone_os_provider.dart';
import '../screens/blue_lab_screen.dart';
import '../screens/character_profile_screen.dart';
import '../screens/customize_screen.dart';
import '../screens/evidence_vault_screen.dart';
import '../screens/hacking_tool_screen.dart';
import '../screens/notes_screen.dart';
import '../screens/phone_inbox_screen.dart';
import '../screens/player_profile_screen.dart';
import '../screens/settings_screen.dart';
import '../screens/store_screen.dart';
import 'chat_room_screen_route.dart';

/// Leave-and-resume for the Phone OS (spec §10.3: "resumes exactly where it
/// left off").
///
/// [PhoneRouteObserver] mirrors the tracked portion of the navigator stack
/// as descriptors (`home`, `inbox`, `chat:dm_kai`, `notesEditor:<id>`, …)
/// and serialises it into [PhoneOsState.navStack] on every change. Home, on
/// entry, replays the persisted descriptors above itself, so killing the
/// app inside a chat relaunches into that chat.
///
/// Only OS routes are tracked. Sheets, the store modal, the puzzle overlay
/// and the title flow have no tracked names and never touch the persisted
/// stack — which is also what makes the mirror safe to maintain by pure
/// push/pop bookkeeping: untracked routes come and go above the tracked
/// ones without disturbing the list.
///
/// The one delicate moment is relaunch: the fresh Home push would happily
/// serialise `home` over the top of the stack we are about to restore. The
/// observer therefore suppresses exactly its first tracked push of the
/// process; Home reads the persisted value in its first frame and re-pushes
/// the rest, at which point the mirror and the persisted stack agree again.
class PhoneRouteObserver extends NavigatorObserver {
  PhoneRouteObserver({required this.onStackChanged});

  /// Called with the serialised stack (`home|inbox|chat:dm_kai`) whenever
  /// the tracked stack changes.
  final void Function(String serialized) onStackChanged;

  final List<String> _stack = <String>[];
  bool _seeded = false;

  /// Test/observer introspection: the current tracked descriptors.
  List<String> get trackedStack => List<String>.unmodifiable(_stack);

  void _emit() => onStackChanged(_stack.join('|'));

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final String? desc = descriptorForSettings(route.settings);
    if (desc == null) return;
    _stack.add(desc);
    if (!_seeded) {
      // Relaunch: Home landed first and the persisted stack is still the
      // one Home is about to read. Stay silent until it re-pushes.
      _seeded = true;
      return;
    }
    _emit();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (descriptorForSettings(route.settings) == null) return;
    if (_stack.isNotEmpty) _stack.removeLast();
    _emit();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null &&
        descriptorForSettings(oldRoute.settings) != null &&
        _stack.isNotEmpty) {
      _stack.removeLast();
    }
    if (newRoute != null) {
      final String? desc = descriptorForSettings(newRoute.settings);
      if (desc != null) _stack.add(desc);
    }
    _emit();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    final String? desc = descriptorForSettings(route.settings);
    if (desc == null) return;
    final int index = _stack.lastIndexOf(desc);
    if (index >= 0) _stack.removeAt(index);
    _emit();
  }
}

/// The observer the app root installs. It writes through the provider so
/// the persisted stack survives the process (spec §10.3).
final phoneRouteObserverProvider = Provider<PhoneRouteObserver>((Ref ref) {
  return PhoneRouteObserver(
    onStackChanged: (String stack) =>
        ref.read(phoneOsProvider.notifier).saveNavStack(stack),
  );
});

/// Maps route settings to a stack descriptor, or null for routes the OS
/// does not track (sheets, modals, the puzzle overlay, title flow).
String? descriptorForSettings(RouteSettings settings) {
  final String? name = settings.name;
  final Object? arg = settings.arguments;
  switch (name) {
    case 'phone':
      return 'home';
    case 'inbox':
    case 'notes':
    case 'blue':
    case 'evidence':
    case 'profile':
    case 'settings':
    case 'store':
    case 'customize':
    case 'tunerManual':
      return name;
    case 'chat':
    case 'dossier':
    case 'notesEditor':
      return arg is String && arg.isNotEmpty ? '$name:$arg' : null;
    default:
      return null;
  }
}

/// The route a descriptor restores to, or null when it cannot be rebuilt
/// (unknown kind, missing argument, deleted note). Settings are stamped
/// with the same names the live pushes use, so the observer rebuilds the
/// identical stack while restoring.
Route<dynamic>? routeForDescriptor(String descriptor, List<PlayerNote> notes) {
  if (descriptor.isEmpty || descriptor == 'home') return null;
  final int colon = descriptor.indexOf(':');
  final String kind = colon < 0 ? descriptor : descriptor.substring(0, colon);
  final String arg = colon < 0 ? '' : descriptor.substring(colon + 1);
  switch (kind) {
    case 'inbox':
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'inbox'),
        builder: (BuildContext _) => const PhoneInboxScreen(),
      );
    case 'chat':
      return arg.isEmpty ? null : chatRoomRoute(arg);
    case 'notes':
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'notes'),
        builder: (BuildContext _) => const NotesScreen(),
      );
    case 'notesEditor':
      final bool exists =
          notes.any((PlayerNote note) => note.id == arg);
      return exists
          ? MaterialPageRoute<void>(
              settings: RouteSettings(name: 'notesEditor', arguments: arg),
              builder: (BuildContext _) => NoteEditorScreen(noteId: arg),
            )
          : null;
    case 'blue':
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'blue'),
        builder: (BuildContext _) => const BlueLabScreen(),
      );
    case 'evidence':
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'evidence'),
        builder: (BuildContext _) => const EvidenceVaultScreen(),
      );
    case 'profile':
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'profile'),
        builder: (BuildContext _) => const PlayerProfileScreen(),
      );
    case 'settings':
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'settings'),
        builder: (BuildContext _) => const SettingsScreen(),
      );
    case 'store':
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'store'),
        builder: (BuildContext _) => const StoreScreen(),
      );
    case 'customize':
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'customize'),
        builder: (BuildContext _) => const CustomizeScreen(),
      );
    case 'dossier':
      return arg.isEmpty
          ? null
          : MaterialPageRoute<void>(
              settings: RouteSettings(name: 'dossier', arguments: arg),
              builder: (BuildContext _) =>
                  CharacterProfileScreen(characterId: arg),
            );
    case 'tunerManual':
      // The identity the Home grid's Signal Tuner icon opens with (§5
      // manual mode). Story-launched puzzles are never restored: they ride
      // the overlay host, carry no tracked name, and re-asking the story
      // for one is the interpreter's job on resume, not ours.
      return MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'tunerManual'),
        builder: (BuildContext _) => const HackingToolScreen(
          puzzleId: 'manual_relay_probe',
          difficulty: 'medium',
          targetFile: 'vid_abigail_corrupted_01.mp4',
          manual: true,
        ),
      );
    default:
      return null;
  }
}

/// Replays a persisted stack above the current route (Home). Entries that
/// cannot be rebuilt are skipped; `home` entries are the floor the current
/// Home already provides.
void restoreNavStack(
  BuildContext context,
  String serialized,
  List<PlayerNote> notes,
) {
  if (serialized.isEmpty) return;
  final NavigatorState navigator = Navigator.of(context);
  for (final String descriptor in serialized.split('|')) {
    final Route<dynamic>? route = routeForDescriptor(descriptor, notes);
    if (route != null) navigator.push(route);
  }
}
