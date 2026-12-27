import '../../core/i18n/app_localizations.dart';
import '../../models/cast_member.dart';

/// The cast dossier: who these people are when they are not being interrogated
/// by the plot.
///
/// Written from the character bibles (Jessica / Abigail / Beatrice / Maya / Kai,
/// plus Kathy and the two at home). Voice notes here match how each of them is
/// *supposed* to write in the `.ntb` scripts. The scripts are the source of
/// truth for dialogue, this file is the source of truth for identity.
abstract final class CastDirectory {
  static const List<CastMember> island = <CastMember>[
    CastMember(
      id: 'jessica',
      name: 'Jessica',
      role: 'Scientist',
      age: '27',
      pronouns: 'she / her',
      tagline: 'Says the exact number. Every time.',
      bio: 'Runs on cold coffee and worse sleep. She narrates her own life like a '
          'nature documentary: "the sample degrades in eleven minutes, not ten." '
          'And she corrects people mid-sentence without noticing. The precision is '
          'not arrogance; it is the only thing she can control. Her mother starts '
          'treatment next month, her last lab still owes her three months of '
          'overtime, and she has done the arithmetic on what this contract covers. '
          'When a detail does not add up on the island, she is the first to say so '
          'out loud, and the first to regret it.',
      voice: '"Eleven minutes. Not ten. There is a difference and it is my job."',
      fields: <CastField>[
        CastField('ROLE', 'Lab lead, contract hire'),
        CastField('BASED', 'Wing A, third bench'),
        CastField('THEN', 'Research associate, contract not renewed'),
        CastField('NOW', 'Hired for the Sector Four launch'),
      ],
      relation: 'your ride home. You two came out together, and you are the one '
          'who talked her into the contract',
      lastSeen: 'Wing A lit lab, 00:47',
      wristband: 'red: Wing A, lab access',
      bioMore: 'The precision is not arrogance; it is the only thing she can '
          'control. Her mother starts treatment next month, her last lab still '
          'owes her three months of overtime, and she has done the arithmetic on '
          'what this contract covers. When a detail does not add up on the '
          'island, she is the first to say so out loud, and the first to regret '
          'it.',
      secretPrompt: 'Something she has not told you about the samples.',
      secretFlag: 'maya_photo_clue',
      secretRevealed: 'The eleven-minute sample was not hers to run. She logged '
          'it under a dead colleague\'s initials and she has been waiting for '
          'someone to notice.',
    ),
    CastMember(
      id: 'abigail',
      name: 'Abigail',
      role: 'Photographer',
      pronouns: 'she / her',
      tagline: 'Shoots everything. Says nothing on the record.',
      bio: 'Takes pictures the way other people take notes: forty of the pier '
          'before breakfast, because one of them will be the one that matters. '
          'Calls everyone by a nickname and narrates horror films like she is '
          'reviewing them for a friend. That is the surface. Underneath, she has '
          'read Crime and Punishment four times and thinks about guilt the way '
          'other people think about money: who has it, who earned it, who is '
          'carrying someone else\'s. She jokes first and understands second, and '
          'that order has never once protected her.',
      voice: '"I got four seconds of it before the signal died. Four seconds is '
          'evidence. It is not nothing."',
      fields: <CastField>[
        // One job line, not two: the role above already says Photographer, so
        // repeating "photographer. Freelance photographer / videographer" read
        // like a typo in her own file.
        CastField('ROLE', 'Freelance photographer / videographer'),
        CastField('BASED', 'Wherever the light is'),
        CastField('THEN', 'Travel and wildlife commissions'),
        CastField('NOW', 'Documenting the launch, and the crew'),
      ],
      relation: 'the one who took your side before she knew the facts',
      lastSeen: 'Wing B stairwell, 00:41',
      wristband: 'amber: visitor, no wing access',
      secretPrompt: 'What she was actually filming when the jammer hit.',
      secretFlag: 'hack_1_success',
      secretRevealed: 'She was not filming the launch. She was filming who went '
          'into the records room after midnight, and she got four seconds of it '
          'before they cut her off.',
    ),
    CastMember(
      id: 'beatrice',
      name: 'Beatrice',
      role: 'Genetic engineer',
      pronouns: 'she / her',
      tagline: 'Read all twenty-two pages. Has the citations.',
      bio: 'Blunt to the point of discomfort, and completely uninterested in being '
          'liked about it. She read every clause of the contract, counted the '
          'crates on the dock, and will tell you which page a rule is on if you '
          'argue with her. She used to take Jessica\'s shouting as an assistant. '
          'The details Jessica corrects now are details Beatrice already fixed. '
          'When she took Jessica\'s old job it was not a betrayal, it was a '
          'promotion with a witness. Family means something specific to her: you '
          'do not get to lie to her and then call her cousin.',
      voice: '"Page four, subsection two. I am not guessing and I am not '
          'repeating myself."',
      fields: <CastField>[
        CastField('ROLE', 'Independent genetic consultant'),
        CastField('BASED', 'Lab and records room'),
        CastField('THEN', "Jessica's assistant"),
        CastField('NOW', 'Consultant, and your cousin'),
      ],
      relation: 'your cousin. The one who gets seated in the middle of the boat',
      lastSeen: 'records room, 00:52',
      wristband: 'red: Wing A, lab access',
      secretPrompt: 'Something she has not told the group about the contract.',
      secretFlag: 'trust_beatrice',
      secretRevealed: 'She has read the clause nobody else has: the one that says '
          'what happens to the crew if the site is sealed before the launch. She '
          'has been staying close to Jessica to decide whether to say it out '
          'loud.',
    ),
    CastMember(
      id: 'maya',
      name: 'Maya',
      role: 'Graphic designer',
      pronouns: 'she / her',
      tagline: 'Makes it beautiful. Keeps the files.',
      bio: 'The one who knows how you think, because she has been watching since '
          'you were both children. Warm, funny, allergic to conflict, first to '
          'defuse a fight and last to say what she actually wants. She lost her '
          'parents at fifteen and was raised by an aunt who did her best; she '
          'does not talk about it. On the island she is doing exactly what she '
          'does at home: polishing other people\'s work until it looks '
          'effortless, and nobody asks what B.H. said to her when they hired '
          'her, or why the requests come in at two in the morning.',
      voice: '"Blue and white. Clean. They loved it. I was awake until two, but '
          'they loved it."',
      fields: <CastField>[
        CastField('ROLE', 'Brand and visual design'),
        CastField('BASED', 'The media room'),
        CastField('THEN', 'Freelance, three months behind on invoices'),
        CastField('NOW', 'Contract hire for the launch materials'),
      ],
      relation: 'your oldest friend, since before either of you could drive',
      lastSeen: 'media room, 01:03',
      wristband: 'blue: media and design',
      secretPrompt: 'Why the requests come in at two in the morning.',
      secretFlag: 'ev_maya_burner',
      secretRevealed: 'The second phone is not for work. B.H. gave her a number '
          'that only they use, and she has been answering it because they have '
          'something on her she has never told you.',
    ),
    CastMember(
      id: 'kai',
      name: 'Captain Kai',
      role: 'Boat captain',
      pronouns: 'he / him',
      tagline: 'Engine on. Anchor down. Waiting.',
      bio: 'Twelve years running this coastline and he can read weather by the '
          'colour of the water. Hired to bring the crew out and stay on standby '
          'half a mile offshore, triple his normal rate, engine running, which '
          'is not how standby works and he knows it. Two kids, a wife who thinks '
          'the money is too clean, and a promise to his youngest about a boat '
          'ride. He is not brave in the way the news means it. He is a man who '
          'counts what he stands to lose before he moves, and right now the '
          'account is very badly balanced.',
      voice: '"I do not break promises to my kids. That is not a speech. It is the '
          'one rule I have."',
      fields: <CastField>[
        CastField('ROLE', 'Charter captain, contracted'),
        CastField('BASED', 'Anchored off the south cove'),
        CastField('THEN', 'Twelve years on this route'),
        CastField('NOW', 'Standing by, engine warm'),
      ],
      relation: 'the stranger you are all trusting with the way out',
      lastSeen: 'south cove, anchored offshore, never comes ashore',
      wristband: 'none. He never comes ashore',
      secretPrompt: 'What B.H. is paying him that he has not mentioned.',
      secretFlag: 'ev_southwest_inlet',
      secretRevealed: 'The rate is triple his usual because the contract says '
          'standby, not rescue. He has been reading that difference all night '
          'and has not decided which one he is doing yet.',
    ),
    CastMember(
      id: 'kathy',
      name: 'Kathy',
      role: 'Operations manager',
      pronouns: 'she / her',
      tagline: 'Rules because she has seen the alternative.',
      bio: 'Senior Operations Manager for B.H. at Sector Four, ten years on remote '
          'sites before that, and military before that. She gives safety briefings '
          'in a flat voice because she has delivered the other kind of briefing: '
          'the one after someone ignored a marker. She runs the site tightly and '
          'is not apologetic about it. Lately she has started to say things off the '
          'record, then ask you to forget she said them, which is not how a person '
          'talks when they still believe in the company that pays them.',
      voice: '"Protocol is not there to annoy you. It is there because I have '
          'already been to the funeral."',
      fields: <CastField>[
        CastField('ROLE', 'Senior Operations Manager'),
        CastField('BASED', 'Front desk, Sub-Level A'),
        CastField('THEN', 'Military logistics'),
        CastField('NOW', 'Runs Sector Four'),
      ],
      relation: 'the person who decides whether you are allowed to leave',
      lastSeen: 'front desk, Sub-Level A, 00:39',
      wristband: 'black: site authority',
      secretPrompt: 'Something she has not put in an incident report.',
      secretFlag: 'trust_kathy',
      secretRevealed: 'She logged the corridor camera as faulty three days before '
          'it went dark. It was not faulty. She turned it off and has not written '
          'down why.',
    ),
  ];

  static const List<CastMember> home = <CastMember>[
    CastMember(
      id: 'mom',
      name: 'Mom',
      role: 'Home',
      pronouns: 'she / her',
      tagline: 'Asks about the boat. Asks if you ate.',
      bio: 'Wants to know that everyone got on the boat safely and that the '
          'pancakes did not go cold. Texts in full sentences, sends the same '
          'heart emoji every time, remembers exactly which scarf she borrowed and '
          'washed. She is not in the story the way the island is, and that is '
          'precisely why the texts land the way they do.',
      voice: '"Tell Beatrice to sit in the middle of the boat. She gets seasick."',
      isHome: true,
      relation: 'your mother',
      lastSeen: 'home, awake, 01:12',
      fields: <CastField>[
        CastField('ROLE', 'Home'),
        CastField('BASED', 'The house'),
      ],
    ),
    CastMember(
      id: 'sister',
      name: 'Chloe',
      role: 'Sister',
      pronouns: 'she / her',
      tagline: 'Timed it. Five minutes.',
      bio: 'Younger, sharper about people than she gets credit for, and deeply '
          'unimpressed that her sibling\'s friends got a private island contract '
          'and she got pancakes. She is the one who searched for B.H. at midnight '
          'and found nothing, then said "that is weird, right" in the way that '
          'means she already knows the answer.',
      voice: '"Every company has a bad website. They do not even have a bad '
          'website."',
      isHome: true,
      relation: 'your younger sister',
      lastSeen: 'home, still awake, 01:20',
      fields: <CastField>[
        CastField('ROLE', 'Home'),
        CastField('BASED', 'The house'),
      ],
    ),
  ];

  static CastMember? byId(String id) {
    final String key = id.trim().toLowerCase();
    for (final CastMember member in <CastMember>[...island, ...home]) {
      if (member.id == key) return member;
    }
    return null;
  }

  /// [byId] in the reader's language: the dossier copy (role, bio, voice,
  /// relation, secrets) resolved through the strings, English underneath
  /// for anything missing.
  static CastMember? byIdFor(String id, AppLocalizations l10n) =>
      byId(id)?.localized(l10n);
}
