import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';
import 'package:no_tide_back/models/player_profile.dart';
import 'package:no_tide_back/providers/auth_store_provider.dart';
import 'package:no_tide_back/ui/widgets/choice_drawer.dart';

void main() {
  testWidgets('reply option interpolates the player name before display',
      (WidgetTester tester) async {
    const NtbNode reply = NtbNode(
      name: 'reply',
      params: <String, String>{'text': "hi Kathy, I'm {player_name}"},
      freeArgs: '',
      children: <NtbNode>[],
      lineNumber: 1,
      partNumber: 1,
    );

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 360,
              child: ChoiceDrawer(
                options: const <NtbNode>[reply],
                economy: const PlayerEconomyState(),
                profile: const PlayerProfile(playerName: 'Rae'),
                onSelected: (NtbNode _) {},
              ),
            ),
          ),
        ),
      ),
    );

    expect(find.text("hi Kathy, I'm Rae"), findsOneWidget);
    expect(find.text("hi Kathy, I'm {player_name}"), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
