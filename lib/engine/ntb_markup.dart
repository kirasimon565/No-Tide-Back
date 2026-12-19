/// Inline markup used by the `.ntb` scripts, applied before text reaches a
/// bubble.
///
/// The scripts were exported from an authoring tool that uses a bracketed
/// "entity" token:
///
///     let me have my 【entity-American Horror Story¦canonical_name=American Horror Story】 fantasy
///
/// The interpreter used to pass that string straight through, so the player read
/// `【entity-…¦canonical_name=…】` inside a chat bubble. Here it becomes the plain
/// words it names — which is what the author meant, and what any reader can
/// understand in any language.
abstract final class NtbMarkup {
  /// `【…】` with optional `¦key=value` attributes after the label.
  static final RegExp _entity = RegExp(r'【([^】]*)】');

  /// Markdown-ish emphasis that the authoring tool also emits.
  static final RegExp _bold = RegExp(r'\*\*([^*]+)\*\*');

  /// Reduces a script string to the text a player should read.
  static String clean(String input) {
    if (input.isEmpty) return input;
    String out = input;

    if (out.contains('【')) {
      out = out.replaceAllMapped(_entity, (Match match) {
        final String body = match.group(1) ?? '';
        // `entity-Label¦canonical_name=Label` → `Label`
        String label = body;
        if (label.toLowerCase().startsWith('entity-')) {
          label = label.substring('entity-'.length);
        }
        final int pipe = label.indexOf('¦');
        if (pipe != -1) label = label.substring(0, pipe);
        // A bare token with no label falls back to the canonical name, if any.
        if (label.trim().isEmpty) {
          final Match? canonical =
              RegExp(r'canonical_name=([^¦】]*)').firstMatch(body);
          label = canonical?.group(1) ?? '';
        }
        return label.trim();
      });
      // Anything unterminated is worse than nothing: never show the bracket.
      out = out.replaceAll('【', '').replaceAll('】', '');
    }

    // The authoring tool's emphasis markers are not rendered by this UI.
    out = out.replaceAllMapped(_bold, (Match m) => m.group(1) ?? '');
    return out.replaceAll('¦', '').trim();
  }
}
