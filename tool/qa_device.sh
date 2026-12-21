#!/usr/bin/env bash
# On-device QA for a RELEASE build, on your own phone.
#
#   tool/qa_device.sh                 # check the phone, then print the script
#   tool/qa_device.sh --install       # build the release APK and install it
#   tool/qa_device.sh --build-only    # just build the sideloadable APK
#
# Why a script instead of a checklist: everything below is a thing that has
# either broken in this app before, or only breaks on a real device. The unit
# suite cannot see any of it - no emulator, no camera, no lock screen, no
# airplane mode, no cheap hardware decoder.
#
# Read the numbered sections in order on the phone. Each one says what to do,
# what SHOULD happen, and what counts as a failure. Note the F-numbers of any
# failures; they are ordered by how much they would hurt on release day.
set -uo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

MODE="${1:-print}"

# ---------------------------------------------------------------------------
# 0. The phone
# ---------------------------------------------------------------------------
ADB="${ADB:-$(command -v adb || true)}"
if [ -z "$ADB" ] && [ -n "${ANDROID_HOME:-}" ]; then
  ADB="$ANDROID_HOME/platform-tools/adb"
fi

device_ok=0
if [ -n "$ADB" ] && [ -x "$ADB" ]; then
  DEV=$("$ADB" devices | awk 'NR>1 && $2=="device" {print $1; exit}')
  if [ -n "${DEV:-}" ]; then
    device_ok=1
    echo "Phone: $DEV"
    echo "  model : $("$ADB" -s "$DEV" shell getprop ro.product.model | tr -d '\r')"
    echo "  android: $("$ADB" -s "$DEV" shell getprop ro.build.version.release | tr -d '\r') (API $("$ADB" -s "$DEV" shell getprop ro.build.version.sdk | tr -d '\r'))"
    echo "  abi   : $("$ADB" -s "$DEV" shell getprop ro.product.cpu.abi | tr -d '\r')"
    echo "  free  : $("$ADB" -s "$DEV" shell df -h /data | awk 'NR==2 {print $4}') available"
  else
    echo "No authorised phone attached. Plug it in, enable USB debugging, accept the prompt."
  fi
else
  echo "adb not found. Install platform-tools, or set ADB=/path/to/adb."
  echo "(You can still run the manual script below without a cable.)"
fi

# ---------------------------------------------------------------------------
# Build + install
# ---------------------------------------------------------------------------
if [ "$MODE" = "--build-only" ] || [ "$MODE" = "--install" ]; then
  echo
  echo "Building the release APK..."
  # A sideload build from a laptop is signed with whatever keystore
  # android/key.properties points at. If that is missing, the build now fails
  # instead of quietly shipping a debug-signed APK - see tool/setup_signing.sh.
  if [ ! -f android/key.properties ]; then
    echo "::error::android/key.properties is missing, so a release build cannot be signed."
    echo "Run tool/setup_signing.sh /path/to/your-upload-keystore.jks first."
    exit 1
  fi
  tool/build.sh apk || exit 1
  APK="build/app/outputs/flutter-apk/app-release.apk"
  tool/verify_release_signature.sh "$APK" || exit 1

  if [ "$MODE" = "--install" ] && [ "$device_ok" = "1" ]; then
    echo
    echo "Installing over the top (keeps your save)..."
    "$ADB" -s "$DEV" install -r "$APK"
    echo
    echo "Crash reports for this build: open the app once, then check"
    echo "  https://console.firebase.google.com/project/no-tide-back/crashlytics"
    echo "Release builds upload within a few minutes of the app being opened."
  else
    echo
    echo "APK ready: $APK"
    echo "Copy it to the phone and install, or re-run with --install and a cable."
  fi
fi

cat <<'SCRIPT'

=============================================================================
  NO TIDE BACK - ON-DEVICE QA, RELEASE BUILD
  Tick each line. Anything unticked is an F-number in the summary.
=============================================================================

BEFORE YOU START
  [ ] Install the RELEASE build (not the debug one). Check: no "DEBUG" label in
      the store sheet's footer, and the version on the splash matches version.yml.
  [ ] Turn WiFi off, then back on, once. A build that only works on WiFi is a bug.
  [ ] Note the phone model and Android version at the top of your notes.
  [ ] Uninstall any older copy first if the release refuses to install over it.
      (It should install over it - same key, same id. If it does not, that is
      F1 below.)

-----------------------------------------------------------------------------
F1 - THE SIGNING KEY  (worst failure: blocks the Play upload entirely)
  [ ] Release build installs OVER an existing install without "app not installed".
  [ ] If it refuses: the key on this build differs from the one already on the
      phone. Do not ship. Fix the keystore, not the phone.
  [ ] `tool/verify_release_signature.sh <apk>` says OK, not "Android Debug".

-----------------------------------------------------------------------------
F2 - COLD START ON A SLOW PHONE  (Play kills installs over 1.09% crash rate)
  [ ] Force-stop the app, then open it. Time it. From tap to the studio intro
      should be under ~4 seconds on a mid-range phone. Over 8s is a problem.
  [ ] It must never show a blank/white frame for more than a second.
  [ ] Open it 3 times in a row. No crash, no freeze on the third.

-----------------------------------------------------------------------------
F3 - THE DECRYPTION PUZZLE AND THE 6.8 MB VIDEO
  [ ] Play to the video message in Part 1 (Abigail sends the corrupted clip).
  [ ] The bubble shows VHS static, NOT a black box and NOT an error.
  [ ] Run the decryption tool. On the second device, does the input lag?
      On a cheap phone the slider can drop frames - note it.
  [ ] On a correct answer: the frame appears within ~2 seconds.
  [ ] Tap the decrypted frame. The video must actually play - audio and picture.
      A black box with sound, or sound with no picture, is F3. This is the most
      common real-device video failure and nothing in CI can catch it.
  [ ] Scrub/pause it. Close the viewer. The chat must still be scrolled right.

-----------------------------------------------------------------------------
F4 - AUDIO UNDER PRESSURE  (the app has 5 audio players and a music bed)
  [ ] Music plays when you enter the decryption scene.
  [ ] Press the phone's volume keys - the game respects the media stream.
  [ ] Lock the phone while music is playing, wait 10s, unlock.
      Music should continue or resume - not double up (two copies playing at
      once is a real failure: it means a player was not disposed).
  [ ] Take an incoming call or play a voice memo from another app. Game audio
      should duck or stop, and come back when the call ends.
  [ ] Background the game for 2 minutes. Come back. No machine-gun of queued
      sounds firing all at once (that is F4 - it means timers kept running).
  [ ] Silence the phone (ringer off). Game SFX should follow the media volume,
      not the ringer. Typing ticks should still be audible at low volume.

-----------------------------------------------------------------------------
F5 - SAVING AND RESUMING  (losing progress is the one players never forgive)
  [ ] Answer a choice. Force-stop the app from settings. Reopen. Tap CONTINUE.
      You should be at the scene AFTER your choice, not before it.
  [ ] Do it again, but this time lock the phone instead of force-stopping.
      Same result.
  [ ] Kill the app with no network. Reopen offline. It must still resume - the
      local mirror is the source of truth, Firebase only syncs on top.
  [ ] Progress survives an app update (install the same APK again).
  [ ] Evidence you filed is still in the case board after a cold start.

-----------------------------------------------------------------------------
F6 - THE NETWORK GOING AWAY  (this game is played on a bad connection, on purpose)
  [ ] Play with airplane mode ON from the first screen. Everything except
      sign-in must work. Any screen that spins forever is F6.
  [ ] Turn airplane mode on mid-scene. The scene must keep playing.
  [ ] Turn it off again. Whatever was retrying should recover without a restart.
  [ ] Kill WiFi mid-message-send. The UI must say so, not silently drop it.

-----------------------------------------------------------------------------
F7 - SIGN-IN AND GOOGLE PLAY STORE
  [ ] Sign in with Google on a clean install. No "sign_in_failed" (that error
      means the release certificate's SHA-1 is not registered in Firebase).
  [ ] Install from the Play test track with an eligible license-tester account.
      Confirm the configured product IDs and localized prices appear.
  [ ] Test one coin pack and the Multimedia Package end-to-end: purchase,
      client verification, grant, coin consumption/package acknowledgement,
      and restore. Record cloud sync separately from the Play result.
  [ ] Test pending and cancelled purchases; neither may grant content.
  [ ] Sign out, then sign back into the same account. Its local story should
      remain parked while signed out and restore only to that account.

-----------------------------------------------------------------------------
F8 - PURCHASE-GATED STORY CONTENT AND ACCOUNT ISOLATION
  [ ] On a clean account, the balance is zero and the Multimedia Package is
      unowned; the free sample remains readable.
  [ ] Confirm premium choices, boosts, and non-sample Multimedia findings stay
      gated until the account owns the package or spends coins.
  [ ] Confirm a successful Play purchase unlocks the matching content and that
      the grant does not leak to another Google/Firebase account.

  [ ] The Part 4 bonus DMs appear at their intended story point, not early or
      under the wrong Google account.
  [ ] After signing into a second test account, the first account's profile,
      messages, evidence, and progress must not appear. Sign back into the first
      account and verify its local/cloud restore is isolated.

-----------------------------------------------------------------------------
F9 - THE SCREENS THAT ONLY BREAK ON A DEVICE
  [ ] Rotate the phone (if rotation is allowed) - or confirm it is locked to
      portrait. A sideways chat screen is a bug either way.
  [ ] Open the app in split screen / a small window. Nothing should overflow
      with the yellow-and-black stripes Flutter uses for layout errors.
  [ ] Set the system font to the LARGEST size. Walk the chat, the choice drawer,
      and the shop. Text may get big - it must not overlap or clip.
  [ ] Switch the phone to dark mode and back. The app's look must not change
      (it is its own dark theme).
  [ ] Take a screenshot anywhere. Then check the notification tap opens the
      right chat.
  [ ] Change the device clock forward a day, play, change it back. No crash
      (timestamps are allowed to look odd; a crash is not).

-----------------------------------------------------------------------------
F10 - THE ENDING  (nobody in CI has ever watched this on a phone)
  [ ] Play to the stinger. Cards read: NO TIDE BACK / EPISODE 2: SIDE EFFECTS /
      "Episode 2 is on its way."
  [ ] The fade goes to black and then to the waiting screen - no white flash.
  [ ] The waiting screen has no dead buttons. Every tile does something.
  [ ] The multimedia pack block appears AFTER the story resolves, not during the
      climax. Confirm you are not reading bonus files over the cliffhanger.

-----------------------------------------------------------------------------
THEN, ON THE CONSOLE (not the phone)
  [ ] Firebase Crashlytics shows the app. Open it 2 minutes ago and confirm a
      session appears under "Latest releases" - if nothing arrives, reporting
      is not wired, and everything above is being sent into the void.
  [ ] Trigger a real crash once, on purpose, using a debug build: in debug,
      Crash.throwTestCrash() is reachable. Confirm it lands in Crashlytics,
      then confirm the release build does NOT have that path.
  [ ] Play Console -> Android vitals stays empty for the first day. If it is
      not empty, read it before your users do.

=============================================================================
  RECORDING FAILURES
  Use the F-number: "F3 - video plays audio but no picture on a Moto G31".
  That sentence is worth more than a paragraph of description, because F3 tells
  me exactly which subsystem to open.
=============================================================================
SCRIPT

if [ "$MODE" = "--logcat" ] && [ "$device_ok" = "1" ]; then
  echo
  echo "Streaming logcat (Ctrl-C to stop). Relevant lines only:"
  "$ADB" -s "$DEV" logcat -v time \
    flutter:V crashlytics:V FirebaseCrashlytics:V AndroidRuntime:E "*:S"
fi
