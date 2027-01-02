/// The story's in-world clock.
///
/// Messages are stamped from the `@environment time="…"` blocks in the `.ntb`
/// script — five in part 1, two in each later part. That is far too coarse for
/// a messenger screen: every bubble between two anchors carried the *same*
/// timestamp, so the chat appeared frozen (a dozen messages all labelled
/// `03:15 PM`) and only jumped when the next DM or part began.
///
/// This advances the story clock between scripted anchors instead, so
/// consecutive bubbles read like a real conversation while every `@environment`
/// still resets the clock to its authored value.
///
/// **A fixed step per message does not survive a whole episode.** It was two
/// minutes per bubble, which is roughly right for a fifteen-message exchange and
/// catastrophic for a hundred-line scene: part 3 anchors 12:04 AM and plays 107
/// bubbles, so the clock reached **03:38 AM** while other conversations were still
/// happening at 12:04. A player read Jessica's private chat at past 3 a.m. in the
/// same scene the group chat reports her missing at 2 a.m. — and reported exactly
/// that. The size of a segment is a property of the *script*, not of the clock, so
/// the interpreter measures it and passes the working window in
/// ([StoryClock.windowFor]) instead of the clock guessing.
abstract final class StoryClock {
  /// In-world time added per rendered message when no window is supplied.
  ///
  /// A message is a beat of conversation, not an instant. This remains the
  /// fallback for callers that have no script position to measure (a stamp made
  /// outside a run), and is not what an episode uses.
  static const Duration perMessage = Duration(minutes: 2);

  /// Extra gap after a scene change or the start of a new conversation.
  static const Duration perScene = Duration(minutes: 5);

  /// The slowest two adjacent bubbles may be.
  ///
  /// A scene with 25 bubbles between anchors three and a half hours apart would
  /// otherwise put eight minutes between one line and the next, and a text
  /// conversation that pauses that long has stopped being one. When the authored gap
  /// is wider than the messages can fill at this pace the anchors win and the scene
  /// closes early; time then passes between scenes, which is what the script says.
  ///
  /// Four minutes is the widest that still fits part 1's `08:55 AM → 03:15 PM` scene
  /// to its own anchor — 112 messages across a working day, three and a half minutes
  /// each. Any tighter and that scene gives up forty minutes before the time the
  /// script states for it.
  static const Duration maxStep = Duration(minutes: 4);

  /// The fastest two adjacent bubbles may be. Not one second apart, which reads as
  /// a glitch rather than a fast typist.
  static const Duration minStep = Duration(seconds: 5);

  /// Parses `07:42 AM` / `12:05 PM`. Returns null when the text is not a time,
  /// so a malformed script anchor cannot corrupt the clock.
  static DateTime? parse(String? text) {
    if (text == null) return null;
    final RegExpMatch? match =
        RegExp(r'^\s*(\d{1,2}):(\d{2})\s*([AaPp][Mm])\s*$').firstMatch(text);
    if (match == null) return null;

    int hour = int.parse(match.group(1)!);
    final int minute = int.parse(match.group(2)!);
    if (hour < 1 || hour > 12 || minute > 59) return null;

    final bool pm = match.group(3)!.toUpperCase() == 'PM';
    hour %= 12;
    if (pm) hour += 12;
    return DateTime(2026, 1, 1, hour, minute);
  }

  /// `2m ago` / `3h ago` for inbox rows (spec §2). Falls back to the raw
  /// stamp when either side will not parse, and wraps past midnight: story
  /// time is a clock face, so 11:58 PM → 12:05 AM is seven minutes, not a
  /// negative day. Anything a day or more old reads as its clock time.
  static String relativeAgo(String stamp, String now) {
    final DateTime? then = parse(stamp);
    final DateTime? current = parse(now);
    if (then == null || current == null) return stamp;
    int minutes = current.difference(then).inMinutes;
    if (minutes < 0) minutes += 24 * 60;
    if (minutes < 1) return 'now';
    if (minutes < 60) return '${minutes}m ago';
    final int hours = minutes ~/ 60;
    if (hours < 24) return '${hours}h ago';
    return stamp;
  }

  /// `03:17 PM`
  static String format(DateTime time) {
    final int hour24 = time.hour % 24;
    final int hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12;
    final String suffix = hour24 < 12 ? 'AM' : 'PM';
    final String minute = time.minute.toString().padLeft(2, '0');
    return '${hour12.toString().padLeft(2, '0')}:$minute $suffix';
  }

  /// A clock that fits [messageCount] bubbles between two authored anchors.
  ///
  /// This is the rule that makes a scene's timestamps honest. Given `12:04 AM` and
  /// the next anchor's `12:22 AM`, eighteen minutes are spread across however many
  /// bubbles the scene actually has — a hundred bubbles read as a fast exchange
  /// (eleven seconds apart), twelve read as written (ninety seconds apart). Every
  /// bubble lands **between** the two anchors, so no conversation can claim a time
  /// that another conversation in the same scene has not reached yet.
  ///
  /// [authoredGap] is null when the episode has no next anchor (the last scene), and
  /// the fallback step is used.
  static StoryClockWindow windowFor({
    required String anchor,
    required int messageCount,
    String? nextAnchor,
    Duration fallback = perMessage,
    int alreadyDelivered = 0,
  }) {
    final DateTime? start = parse(anchor);
    final DateTime? end = parse(nextAnchor);
    final int floorLast = alreadyDelivered < 0 ? 0 : alreadyDelivered;
    if (start == null) {
      return StoryClockWindow.fixed(
        fallback,
        start: null,
        floorLast: floorLast,
      );
    }
    if (end == null) {
      // No next anchor: the scene runs at the fallback pace, and the episode's own
      // limit becomes the ceiling. The last scene is where the clock ran away
      // furthest — part 3's finale carried 120 bubbles from 12:22 to 04:22, part
      // 4's from 01:03 to 02:45 — because no later anchor existed to contradict it.
      return StoryClockWindow.fixed(
        fallback,
        start: start,
        cap: start.add(StoryClockWindow.episodeEnd),
        floorLast: floorLast,
      );
    }
    // The gap is measured to the *rolled* ceiling, not the raw one: a scene that runs
    // past midnight states its successor as `12:04 AM`, which is an earlier DateTime
    // and would otherwise produce a negative gap, a clamp to the minimum step, and a
    // scene that barely moves.
    final DateTime rolled = _rollAfter(end, start);
    final Duration gap = rolled.difference(start);
    if (gap.inSeconds <= 0) {
      return StoryClockWindow.fixed(
        fallback,
        start: start,
        cap: rolled,
        floorLast: floorLast,
      );
    }
    final int steps = messageCount < 1 ? 1 : messageCount;
    final Duration fitted = Duration(seconds: (gap.inSeconds / steps).floor());
    Duration step = fitted;
    if (step > maxStep) step = maxStep;
    if (step < minStep) step = minStep;
    // The step respects the pace, and [StoryClockWindow.stampAt] still refuses to
    // reach the next anchor: whichever is stricter wins.
    //
    // [alreadyDelivered] is the other half of a resume: the bubbles this scene emitted
    // before the pointer are offset, so the first new one lands where the original run
    // had got to rather than back at the anchor.
    return StoryClockWindow(
      start: start,
      step: step,
      cap: rolled,
      floorLast: floorLast,
    );
  }

  /// [time] moved onto the day after [after] unless it is already later.
  ///
  /// A story that runs through one night states its times without dates, so "after
  /// 11:52 PM" is "12:04 AM" and the arithmetic has to know that means the next
  /// morning. Rolled one whole day at a time, so it is a no-op for a normal forward
  /// anchor.
  static DateTime _rollAfter(DateTime time, DateTime after) {
    DateTime rolled = time;
    while (!rolled.isAfter(after)) {
      rolled = rolled.add(const Duration(days: 1));
    }
    return rolled;
  }

  /// Advances [current] by one message. [sceneChanged] adds the scene gap.
  ///
  /// Midnight rolls over naturally; the script never states a date, so only the
  /// wall-clock reading matters.
  static String advance(
    String current, {
    Duration step = perMessage,
    bool sceneChanged = false,
  }) {
    final DateTime anchor = parse(current) ?? DateTime(2026, 1, 1, 8, 0);
    final DateTime next = anchor
        .add(step)
        .add(sceneChanged ? perScene : Duration.zero);
    return format(next);
  }
}

/// The working window for one scene: where it starts, how far apart its bubbles
/// are, and the authored time it must not pass.
///
/// An immutable value rather than three loose arguments, because it is computed
/// once per scene by the interpreter and then consulted for every bubble, and
/// because "the scene ends at" is the part that used to be missing entirely.
final class StoryClockWindow {
  /// How long the story clock may run after an episode's last anchor.
  ///
  /// The season is one night and the finale ends at first light, so four hours from
  /// the last anchor is already generous for a scene that is only a conversation.
  static const Duration episodeEnd = Duration(hours: 4);

  StoryClockWindow({
    required this.start,
    required this.step,
    this.cap,
    this.floorLast = 0,
  });

  /// A window with an even step and no next anchor.
  factory StoryClockWindow.fixed(
    Duration step, {
    DateTime? start,
    DateTime? cap,
    int floorLast = 0,
  }) =>
      StoryClockWindow(
        start: start,
        step: step,
        cap: cap,
        floorLast: floorLast,
      );

  /// Where the scene opens, from its `@environment time=`.
  final DateTime? start;

  /// In-world time between two consecutive bubbles.
  final Duration step;

  /// The next authored anchor. No bubble may be stamped at or past it.
  final DateTime? cap;

  /// Messages already delivered in this scene before a resume, so a run picked up
  /// mid-scene continues the same window instead of restarting it.
  final int floorLast;

  /// Whether this scene has opened a new conversation, so the gap keeps applying to
  /// the bubbles after the first one. Mutable because the window is consulted once per
  /// bubble; it only ever goes from false to true, and it is per-scene.
  bool _opened = false;

  /// [cap] placed on the scene's own calendar day, which is the only day that matters
  /// here.
  ///
  /// The script states wall-clock times and never a date, so a season running through
  /// one night writes the scene after `11:52 PM` as `12:04 AM` — an *earlier* `DateTime`
  /// than the one it follows. Taken literally, the ceiling sat before the scene began and
  /// every bubble was clamped onto the anchor: part 2's last scene stamped all 88 of its
  /// messages at 11:52 PM. Nothing displayed the date, so the stamps looked merely
  /// repetitive rather than wrong.
  DateTime? get endsAt {
    final DateTime? limit = cap;
    if (limit == null) return null;
    return StoryClock._rollAfter(limit, start ?? DateTime(2026, 1, 1, 8, 0));
  }

  /// The stamp for the bubble at [index] (1-based within the scene).
  ///
  /// [sceneChanged] marks the **first** bubble of a new conversation, and it does not
  /// move that bubble on its own: a conversation gap belongs to the scene, so it is
  /// carried by every stamp in it. Moving only line one is what made a short scene
  /// run backwards — Kai's first DM is five messages between 03:15 PM and 06:40 PM, so
  /// line one was placed at 03:24 with the gap and line two at 03:23 without it.
  String stampAt(int index, {bool sceneChanged = false}) {
    final DateTime? from = start;
    if (from == null) {
      return StoryClock.format(
        DateTime(2026, 1, 1, 8, 0).add(step * (index + floorLast)),
      );
    }
    final int n = index + floorLast;
    if (sceneChanged) _opened = true;
    DateTime wanted = from.add(step * n);
    if (_opened) wanted = wanted.add(StoryClock.perScene);
    final DateTime? limit = endsAt;
    if (limit != null) {
      // A ceiling holds a stamp down; it must never pull one down. Taking the earlier of
      // the wanted time and one minute before the anchor is monotonic on a sequence that
      // already increases, so no bubble lands above the one before it — and the last free
      // minute stays reserved, so the next scene's own time never appears here.
      final DateTime ceiling = limit.subtract(const Duration(minutes: 1));
      if (wanted.isAfter(ceiling)) wanted = ceiling;
    }
    if (wanted.isBefore(from)) wanted = from;
    return StoryClock.format(wanted);
  }
}
