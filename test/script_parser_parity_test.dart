import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:no_tide_back/core/constants/app_config.dart';
import 'package:no_tide_back/engine/ntb_parser.dart';
import 'package:no_tide_back/models/ntb_ast_node.dart';

/// Parser-level twin guarantee for the shipped scripts.
///
/// `tool/script_parity.py` proves the raw files identical line-by-line
/// (modulo display text). The save migration, however, runs on the
/// PARSED program: pointers, remap keys and choice blocks all address
/// `instructions[i]`. If the Dart parser ever produced different
/// instruction streams for two locales — different counts, different
/// order, a choice with different options — every EN save resumed in DE
/// or FR would land on the wrong line. This test parses the real files
/// through the real parser and compares the structures the engine
/// actually executes, ignoring only display text.

Future<NtbProgram> _programFor(String lang) {
  final NtbParser parser = NtbParser(
    assetLoader: (String path) => File(path).readAsString(),
  );
  return parser.parseEpisode(files: AppConfig.allScriptsForLocale(lang));
}

/// Structural equality of two nodes: directive, id, part, indent and the
/// whole child tree — everything except display text.
bool _sameShape(NtbNode a, NtbNode b) {
  if (a.name != b.name ||
      a.param('id') != b.param('id') ||
      a.partNumber != b.partNumber ||
      a.indent != b.indent ||
      a.children.length != b.children.length) {
    return false;
  }
  for (int i = 0; i < a.children.length; i++) {
    if (!_sameShape(a.children[i], b.children[i])) return false;
  }
  return true;
}

String _describe(NtbNode node) =>
    '${node.name}(id=${node.param('id')}, part=${node.partNumber}, '
    'indent=${node.indent}, children=${node.children.length}, '
    'line=${node.lineNumber})';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('EN, DE and FR parse to the same instruction stream', () async {
    final NtbProgram en = await _programFor('en');
    final NtbProgram de = await _programFor('de');
    final NtbProgram fr = await _programFor('fr');

    expect(de.length, en.length, reason: 'DE instruction count drifted');
    expect(fr.length, en.length, reason: 'FR instruction count drifted');
    expect(de.sceneIndex.keys, en.sceneIndex.keys);
    expect(fr.sceneIndex.keys, en.sceneIndex.keys);
    expect(de.partStartIndex, en.partStartIndex);
    expect(fr.partStartIndex, en.partStartIndex);

    for (int i = 0; i < en.length; i++) {
      final NtbNode a = en.instructions[i];
      if (!_sameShape(a, de.instructions[i])) {
        fail('DE instruction $i differs\n  EN: ${_describe(a)}\n'
            '  DE: ${_describe(de.instructions[i])}');
      }
      if (!_sameShape(a, fr.instructions[i])) {
        fail('FR instruction $i differs\n  EN: ${_describe(a)}\n'
            '  FR: ${_describe(fr.instructions[i])}');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 2)));
}
