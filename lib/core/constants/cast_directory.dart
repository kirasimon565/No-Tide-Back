import '../../models/cast_member.dart';

/// The cast dossier: who these people are when they are not being interrogated
/// by the plot.
///
/// Written from the character bibles (Jessica / Abigail / Beatrice / Maya / Kai,
/// plus Kathy and the two at home). Voice notes here match how each of them is
/// *supposed* to write in the `.ntb` scripts — the scripts are the source of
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
          'nature documentary — "the sample degrades in eleven minutes, not ten" — '
          'and she corrects people mid-sentence without noticing. The precision is '
          'not arrogance; it is the only thing she can control. Her mother starts '
          'treatment next month, her last lab still owes her three months of '
          'overtime, and she has done the arithmetic on what this contract covers. '
          'When a detail does not add up on the island, she is the first to say so '
          'out loud, and the first to regret it.',
      voice: '"Eleven minutes. Not ten. There is a difference and it is my job."',
      fields: <CastField>[
        CastField('ROLE', 'Lab lead, contract hire'),
        CastField('BASED', 'Wing A, third bench'),
        CastField('THEN', 'Research associate — contract not renewed'),
        CastField('NOW', 'Hired for the Sector Four launch'),
      ],
    ),
    CastMember(
      id: 'abigail',
      name: 'Abigail',
      role: 'Photographer',
      pronouns: 'she / her',
      tagline: 'Shoots everything. Says nothing on the record.',
      bio: 'Takes pictures the way other people take notes — forty of the pier '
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
        CastField('ROLE', 'Freelance photographer / videographer'),
        CastField('BASED', 'Wherever the light is'),
        CastField('THEN', 'Travel and wildlife commissions'),
        CastField('NOW', 'Documenting the launch — and the crew'),
      ],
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
          'argue with her. She used to take Jessica\'s shouting as an assistant — '
          'the details Jessica corrects now are details Beatrice already fixed. '
          'When she took Jessica\'s old job it was not a betrayal, it was a '
          'promotion with a witness. Family means something specific to her: you '
          'do not get to lie to her and then call her cousin.',
      voice: '"Page four, subsection two. I am not guessing and I am not '
          'repeating myself."',
      fields: <CastField>[
        CastField('ROLE', 'Independent genetic consultant'),
        CastField('BASED', 'Lab and records room'),
        CastField('THEN', "Jessica's assistant"),
        CastField('NOW', 'Consultant — and your cousin'),
      ],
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
          'does at home — polishing other people\'s work until it looks '
          'effortless — and nobody asks what B.H. said to her when they hired '
          'her, or why the requests come in at two in the morning.',
      voice: '"Blue and white. Clean. They loved it. I was awake until two, but '
          'they loved it."',
      fields: <CastField>[
        CastField('ROLE', 'Brand and visual design'),
        CastField('BASED', 'The media room'),
        CastField('THEN', 'Freelance, three months behind on invoices'),
        CastField('NOW', 'Contract hire for the launch materials'),
      ],
    ),
    CastMember(
      id: 'kai',
      name: 'Captain Kai',
      role: 'Boat captain',
      pronouns: 'he / him',
      tagline: 'Engine on. Anchor down. Waiting.',
      bio: 'Twelve years running this coastline and he can read weather by the '
          'colour of the water. Hired to bring the crew out and stay on standby '
          'half a mile offshore — triple his normal rate, engine running, which '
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
    ),
    CastMember(
      id: 'kathy',
      name: 'Kathy',
      role: 'Operations manager',
      pronouns: 'she / her',
      tagline: 'Rules because she has seen the alternative.',
      bio: 'Senior Operations Manager for B.H. at Sector Four, ten years on remote '
          'sites before that, and military before that. She gives safety briefings '
          'in a flat voice because she has delivered the other kind of briefing — '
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
}
