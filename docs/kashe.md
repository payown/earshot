# Kashe — Earshot's Ongoing Story

This file is the living record of Kashe's story. It grows with every Earshot release.

---

## Maintenance contract (read before writing or shipping any chapter)

**This file is the single source of truth for Kashe's story.** The memory note
`project_kashe_story` is only a pointer to this file plus short, in-flight working
notes. If the two ever disagree, this file wins.

Every Kashe chapter is only "shipped" once it is written into this file. The
chapter is not done when it goes out in TestFlight notes, it is done when it lives
here. To prevent drift:

1. **Write the chapter into this file as part of shipping it.** When you draft a
   new chapter for a TestFlight build, add the full chapter (chapter/build
   heading, "What to try first," and Kashe's story) to "The story" below in the
   same change that distributes the build, not later from memory.
2. **Update "Details established so far"** above with any new facts the chapter
   revealed about Kashe, so future chapters stay consistent.
3. **The chapter number and build number must match what actually deployed.**
   If they diverged (pubspec vs App Store Connect), note the real numbers.
4. **Every chapter is 4000 characters or fewer.** That covers the whole chapter
   (the "What to test" section plus the story). The full chapter is the text that
   ships to TestFlight as the `--notes` payload, so there is no separate condensed
   version. Verify before shipping with `wc -m` on the chapter text; if it is over
   2500, tighten and re-count before deploying.
5. **Do not leave a chapter only in a memory note or only in App Store Connect.**
   Those are not the record. This file is.
6. The `earshot-kashe` agent and the TestFlight story protocol both treat this
   write-back as a required, non-skippable step.

---

## Prompt for Claude (web or any session)

Use this prompt to continue the story, generate social content, or write a Substack post.

```
You are helping write content for Earshot, an accessibility-first podcast player for iOS built by Michael Babcock at Payown Media. Earshot is free, open source (MIT), and built specifically for the blind and low vision community. It has a deep connection to the ACB (American Council of the Blind) and the BITS community.

Earshot's TestFlight release notes tell an ongoing story through a recurring character named Kashe. Each build ships a new chapter. The story has no fixed schedule -- it follows the release cadence.

## Voice and style

Write in Michael's voice:
- Direct, conversational, friendly
- Short paragraphs
- No em dashes
- No corporate words (no "instrumental," "crucial," "game changer," "fulfilling," "seamless," "robust")
- Contractions are fine
- First person where appropriate

## Kashe's character

Kashe is a real-feeling person, not a symbol. Her blindness is part of her life, not what defines her.

- **Name:** Kashe
- **Work:** Hands-on, like home healthcare -- visiting clients, always moving between places
- **Creative side:** Makes things, plays something, or writes. Personal, not public.
- **Listens to podcasts:** Background listener. Always on. Podcasts fill the drives, the space between clients, the time her hands are busy doing something else.
- **Personality:** Warm but direct. Quietly funny -- the joke lands before you realize she made one. Independent to a fault -- she'll struggle with something alone for three days before asking for help. People in her community come to her with tech questions. She helps them and then deals with her own problems solo.
- **Technology:** Competent and a little impatient. Skeptical by default. She's been burned by apps that promised a lot and delivered nothing. She doesn't say so out loud. She just stops using them.
- **Friend:** Renata -- the one who mentioned Earshot to Kashe in passing. Renata's connection to the app is how Kashe found it.

## Rules for writing Kashe

- She doesn't know she's in a story. She's just a person.
- Reveal details about her life gradually. Don't dump backstory. Let it surface.
- Her relationship with Earshot is earned, not instant. She's skeptical. Trust builds slowly.
- Every chapter that corresponds to a build starts with a plain-language "What to try first" section before Kashe's story.
- The story breathes with the product. No forced cadence or artificial drama.
- Keep new details consistent with what's already been established (see chapters below).

## Details established so far

- Kashe tries a folded dish towel under her chipped cup to soften the sound
  it makes on the kitchen counter (Chapter 148, build 374).

- Renata's neighbor brings out a coffee mug while Renata works on
  the pencil sound on the sidewalk (Chapter 147, build 371).

- Kashe flattened the end of the sixth pencil on the sidewalk to get the
  tapping sound she wanted (Chapter 146, build 370).

- Kashe keeps six pencils in a chipped cup on the windowsill. Renata calls
  them her percussion section (Chapter 145, build 369).

- Kashe tries three coffee cups to match the two pencil taps she hears
  in the ferry interview. She fools Renata (Chapter 144, build 366).

- Kashe sat on the steps to hear the last three minutes of the interview.
  She played the dog part again (Chapter 143, build 362).

- The ferry captain hangs the leash by the wheel. Sometimes the dog comes
  back for another ride (Chapter 142, build 361).

- Renata and the interviewer both wonder who takes the dog’s leash home (Chapter 141, build 360).

- The ferry captain’s granddaughter counts dogs separately. Some swim back.
  Kashe rewinds the interview again (Chapter 140, build 359).

- The ferry captain’s granddaughter counts a passenger again on the return trip.
  Kashe gets to a minute and eleven seconds (Chapter 139, internal build 352).

- The ferry captain’s granddaughter keeps a count on a clipboard. She
  counts her granddad too. Kashe pauses after 58 seconds (Chapter 138,
  build 351).

- Kashe hears the ferry captain’s granddaughter at the end of the interview.
  Renata points her to the next episode, which runs 48 minutes
  (Chapter 137, internal build 350).

- Kashe mistakes two knocks on the piano podcast for someone at her door.
  She sends Renata the clip, and Renata goes downstairs to answer it
  (Chapter 136, build 349).

- Renata sends Kashe a list of 83 podcasts. Kashe picks two about ferries
  and one about a woman who repairs pianos out of a van. Renata listens to
  four shows about tuning pianos (Chapter 135, build 348).

- Kashe listens to the opening seven seconds of an interview about a ferry
  and its supper bell before a client visit. Renata recommended the episode
  (Chapter 134, build 347).

- Kashe opens a podcast from its folder, then returns to that row; a stale Inbox
  selection cannot mark a show Played after it leaves the chosen scope
  (Chapter 131).

- Kashe pauses near the end of a folder run episode and returns to the next
  episode once, without losing her place in the run (Chapter 130).

- Kashe marks an Archers episode Played near its end, keeps the saved place on
  another episode, and finds a missing episode after refreshing her second
  device (Chapter 129).

- Kashe returns to a half-heard interview between client visits and checks its
  saved place before resuming (Chapter 128).

- Kashe opens the Apple Watch Downloads list on her phone before a walk and
  returns to it while choosing an interview (Chapter 125).

- Kashe tests the combined Duo, iPad, and Watch build in place. She listens for
  the words across a phone-to-watch transfer, uses VoiceOver Magic Tap once,
  and checks that choosing an iPad episode stays silent until Play (Chapter 120).

- Kashe compares the last words before a phone-to-watch transfer with the first
  words on the watch, then tries VoiceOver Magic Tap to control playback
  (Chapter 119).

- Kashe asked Renata to leave the five tabs as tabs and put each list beside its
  own details on the open Duo. She checked that selecting an episode stayed
  silent until she pressed Play (Chapter 110).
- Kashe reported a launch crash after an update with the build number and time,
  kept the app installed, and checked her Queue and saved place when the next
  build opened (Chapter 111).
- Kashe used the full player title when the narrow Duo cover left room for
  transport controls but little room for the mini-player title (Chapter 109).
- Kashe noticed the empty mini-player frame on an unfolded Duo and checked
  that it disappeared when no episode was loaded (Chapter 108).
- Kashe borrowed Renata's iPhone Duo to check Earshot's sidebar and playback
  continuity while folding it (Chapter 107).
- Kashe checks that a shared Listening Places folder keeps each device's file
  separate before trusting it with everyday listening (Chapter 106).
- Kashe tests a new Listening Places folder on her Mac, writes a snapshot,
  and reopens Earshot before returning to a folder shared with her phone
  (Chapter 105).
- Kashe expects one clear VoiceOver action for each Quick Actions row; on a
  transport action, she can remove it once and still use the move actions
  (Chapter 103).
- Kashe reorders the player's horizontal transport buttons by the direction
  she hears them move (Chapter 104).
- Kashe checks a name from a paused interview outside a client visit and tests
  VoiceOver after unlocking before going inside (Chapter 101).

- Kashe keeps a few interviews unplayed as reminders and uses episode selection
  to clear the rest of a show's backlog (Chapter 98).

- Kashe keeps finished Queue episodes so she can return to the end she missed, and uses group and episode moves to set her next listening order (Chapter 96).

- Renata sent Kashe a second soup recording with timing for the recipe
  (Chapter 95).

- Kashe compares Light and Balanced compression on Renata's soup recording and returns to Light (Chapter 97).

- Kashe can set a different playback speed for Renata's recipe recording
  without changing the speed of her other audio (Chapter 94).

- Kashe finishes both trouser hems and puts away her sewing things (Chapter 91).

- Renata once sent Kashe a voice recording with a soup recipe after a client
  mentioned it (Chapter 92).

- She uses a Resume Listening shortcut while mending clothes, leaving her phone
  in her coat pocket (Chapter 90).

- She keeps spare buttons from clothes she no longer owns in a tin (Chapter 89).

- She uses a rubber band for grip on a stubborn thermos lid (Chapter 88).

- She sometimes follows a show for one interview Renata recommends and keeps
  it long after listening (Chapter 86).

- She mends the hems of her work trousers herself while listening at night
  (Chapter 85).

- She keeps a small stone a client gave her in the side pocket of her work
  bag, smooth on one side and rough on the other (Chapter 84).
- She works through saved interviews across shows in oldest-first order while
  keeping only the latest news in her Inbox (Chapter 83).
- She has too many podcast subscriptions and knows it
- She was quietly done with her previous app for two months before switching
- Renata mentioned Earshot in passing during a phone call
- Kashe said uh-huh and almost didn't follow up
- She sat with the TestFlight link for a day before downloading it
- She reports problems reluctantly -- drafts messages, deletes them, sends
  them later (Chapter 4); but when two things break at once, she tells
  Renata that same night (Chapter 7)
- She has a regular client visit out past cell signal, and downloads
  episodes the night before for that drive (Chapter 5)
- Renata is her channel for feedback about Earshot -- nephew built it (or is
  connected to it)
- Chapter 9 is the first time Kashe sends Renata a thank-you instead of a
  complaint or bug report -- a small sign of trust building
- Kashe has a small speaker on her windowsill, given to her by a client's
  family last year, never set up until Chapter 10
- Chapter 10 (AirPlay) is a first pass / early feature -- framed as something
  testers should poke at and report roughness on, not a finished feature
- Kashe started using "Group by podcast" on her queue once Earshot opened
  straight to it; she works around bugs herself rather than report them
  (Chapter 11)
- She sends a whole long-form show to the bottom of the queue for the day
  (Chapter 12)
- Kashe keeps a mental "look that up later" list from things hosts mention
  mid-episode -- usually never gets to it (Chapter 13)
- Kashe discovers an Actual Play show by browsing categories instead of using
  the mental lookup list she has carried since Chapter 13.
- Her work means moving mobility equipment: wrestling a wheelchair into her
  trunk, blood pressure cuffs, seatbelts; she pauses constantly, both hands
  busy (Chapter 14)
- She expects Earshot to survive the ordinary gaps in her workday, including
  time in her pocket between client visits (Chapter 67)
- A large OPML library once stopped at the free-plan boundary, then continued
  from the saved place after access was verified; afterward she tuned how much
  VoiceOver said on each row (Chapter 68)
- She listens on both her phone and Mac and wants an open folder record another
  podcast player can eventually understand; in Chapter 69 Earshot begins by
  writing its own listening places without yet reading another device's changes
- The woman on her Tuesday route switched to Earshot and Kashe helped her
  bring her library over via OPML; Kashe is the tech helper in her circle and
  now recommends Earshot "without the asterisk" (Chapter 14)
- Trust arc keeps speeding up: by Chapter 16 she reports a bug the same
  afternoon, measuring it against the Chapter 4 wound but staying instead of
  leaving
- She has a small ~weekly show (two people talking) she "keeps quiet about";
  it's the one she personally lost to a bug (Chapters 17, 19)
- She uses the spoken inbox preview to triage what to play, and it changed a
  decision (Chapter 17)
- Tight morning margin: coffee, queue check, out the door before the first
  client; she normalizes small friction and doesn't report what merely
  "works" (Chapters 18, 21)
- She has a thrice-daily news show; only the latest matters by the time she's
  driving -- the driver for per-show inbox limits, which she tunes by hand
  rather than with a blanket default (Chapter 19)
- She listens at night and drifts off; "Stop after this episode" exists
  because the queue used to roll on or jump to the top while she slept
  (Chapters 19, 20)
- She kept a second app for ~2 years just to export episodes as files (for
  someone who won't install a podcast app); she deletes it once Earshot can
  export files itself -- a trust milestone echoing leaving her old app in
  Chapter 1 (Chapter 20)
- The bottom tab bar is what she uses most, dozens of times a day, glanceless;
  she'd normalized its verbose VoiceOver announcement like a rattle in the car
  (Chapter 21)
- She has a cousin (whose wedding she attended) and a great-aunt; at the wedding
  she drank at the open bar and danced with a tall, cute stranger despite "not
  dancing" -- first time we see her fully off-duty and a little reckless
  (Chapter 22)
- The Flutter-to-SwiftUI rewrite is now canon in her world: she noticed the app
  got rebuilt underneath her ("It was both"); Renata's nephew rebuilt it
  (Chapter 22)
- After the wedding her data was gone on first launch (empty inbox/library) and
  came back on the next launch with order, inbox, and saved position intact; she
  told Renata "I'm choosing to be impressed" (Chapter 22)
- She was the one who originally flagged the confusing "Play or Pause Playing"
  play/pause label to Renata, months before it got fixed (Chapter 22)
- She now sees the inbox count on the Inbox tab itself, not just the heading, so
  she can tell what's waiting from the tab bar before opening it (Chapter 22)
- Her large following (already canon: "too many subscriptions") is what triggered
  the builds 152/153 crash that killed playback ~90 seconds in; she'd started
  bracing for the drop without realizing it was the app, not her earbuds or phone
  (Chapter 50)
- On the build-119 upgrade her data held (shows, queue, and her saved place all
  intact, no empty-shelf morning like the wedding); she found the new
  Settings > Data "Import older data" row (status plus on-demand re-import) and
  valued having a recovery door she controls rather than waiting in the dark
  (Chapter 23)
- Kashe finally moved her own years-old backlog into Earshot via OPML from the
  share sheet; for once the import was the easy part (clean progress screen with
  a running count, no VoiceOver flood), and the inbox already had the most recent
  few episodes of each imported show waiting, so she had something to play right
  away instead of an empty hallway after a big import (Chapter 24)
- Kashe prefers the word "Follow" over "Subscribe" for what she does with shows:
  keeping an ear out, not signing a contract (Chapter 24)
- Kashe had been manually re-enabling "Group by podcast" on nearly every cold
  launch because the setting never persisted, and folded it into her morning
  routine rather than report it; this build makes the grouping choice stick
  across navigation and relaunch (Chapter 25)
- Now that grouping holds, Kashe runs the queue from the show headings; the
  per-group heading actions in the VoiceOver rotor gained Play Group, Sort
  Newest First, Sort Oldest First, and Shuffle Group, and the old standalone
  "Play group" button is gone (sort/shuffle reorder and announce without
  starting audio; only Play Group starts playback). She sorts her thrice-daily
  news show newest first, keeps her long interview show oldest first, and
  shuffles a backlog show she dips into with no plan (Chapter 25)
- Settings now has an Auto-advance section with two toggles, both default ON
  (existing behavior): "Continue after episode ends" (off = stop after every
  episode) and "Continue after group ends" (off = stop when a show's queued
  episodes run out instead of rolling into the next show). The one-off "Stop
  after this episode" player action from Chapter 20 is separate and unchanged.
  This names the night-drift behavior from Chapters 19/20: she'd fall asleep to
  one show and wake to a different one; she leaves "after episode" on and turns
  "after group" off (Chapter 25)
- Earshot now refreshes feeds when she opens or returns to the app, so her inbox
  is current on launch instead of a day behind; she'd given up on it and assumed
  new episodes would "turn up by lunch" on their own clock (Chapter 26)
- The Inbox tab no longer announces its count a second time as a loose standalone
  number when she flicks past it toward Queue; the count is spoken once, on the
  tab itself. She'd taught herself to flick past the stray number (Chapter 26)
- The Library can now be sorted: Alphabetical (ignoring a leading The/A/An, so
  "The Archers" files under A, not T) or Last published (newest-active shows on
  top). It used to be fixed in the order shows were added, burying old follows in
  the middle of a list too long to scan; she keeps it alphabetical (Chapter 26)
- She again invokes the woman on her Tuesday route she'd helped move a library
  over (Chapter 14), who'd once asked how she ever finds anything in a list that
  long (Chapter 26). That woman is named Renata, and the move was an OPML
  subscription list (Chapter 27)
- In a grouped queue, each queued episode's VoiceOver rotor now has Move up /
  Move down that reorder it within its own show's stack only (stepping over
  other shows), and the duplicate "Remove from queue" that used to be listed
  twice is gone. Edge no-ops stay silent. The show headings gained Move Group
  Up / Move Group Down, which move a whole show as a block and return focus to
  the moved heading (Chapter 27)
- Kashe listens largely from earbuds with the phone in a pocket; the earbud /
  lock-screen skip-forward and skip-back controls now skip within the current
  episode instead of jumping to a different episode (they used to register as
  next/previous track). She'd stopped using skip and sat through ads rather
  than fight it (Chapter 27)
- An OPML subscription file now opens directly from Files into Earshot instead
  of stalling (Chapter 27)
- A VoiceOver-responsiveness tune-up with no new buttons: the inbox stopped
  re-fetching itself repeatedly during playback, the episode/queue/bookmark lists
  shed redundant per-focus accessibility work, the player scrubber stopped
  re-announcing its name every second (name said once, live time now in its
  value as elapsed of total), and podcast artwork now decodes off the main thread
  at display size so fast scrolling no longer hitches. Kashe always has audio
  playing, so she feels all of it at once; the through-line is the app no longer
  fighting VoiceOver while a show plays (Chapter 28)
- When a publisher quietly replaced broken audio without publishing a new
  episode, Kashe recovered the existing episode with Refresh episode audio
  instead of unfollowing the show or losing her listening place (Chapter 80)
- The two queue "add" actions were renamed from "Add to queue (top)" / "Add to
  queue (bottom)" to "Play next" / "Add to end of queue"; Play next now inserts
  right after the now-playing episode (front fallback when nothing relevant is
  queued). And because Kashe runs the grouped queue with "Continue after group
  ends" off (Chapter 25), an explicit Play next now overrides that group-edge
  stop for that one advance, so the episode she points at actually plays next
  even across shows; normal auto-advance at group edges still stops (Chapter 29)
- Every value adjuster (playback speed, sleep timer, skip intervals, per-podcast
  limits, and the inbox/download/history settings) is now a VoiceOver Adjustable
  control: flick up to increase, flick down to decrease, value spoken instantly.
  The in-player speed badge changes speed in place by flicking (the full sheet is
  the "Open speed options" rotor action); the sleep timer flicks from Off up
  through the presets to End of episode. Reinforces Kashe operating the app "by
  feel," one-handed from a pocket (Chapter 27), and her night sleep-timer habit
  (Chapters 19/20). She fidgets with speed: ~1.5 for dense shows, ~1.1 for fast
  talkers (Chapter 30)
- Each podcast's episode list now has an All / Unheard filter at the top
  (segmented control); Unheard hides finished episodes, All shows everything,
  defaults to Unheard and is remembered per show, and VoiceOver announces the
  selection plus the new count. And a "Play oldest first" binge action plays a
  show's episodes oldest to newest and keeps rolling through that show instead
  of jumping to a random inbox episode at the end; it respects the active
  All/Unheard filter and leaves the existing queue untouched. Kashe uses it to
  start a show she wants from the very beginning, in order, having given up
  before and listened newest-first; she leaves the filter on Unheard so the
  show stays just what's left as she works through it (Chapter 31)
- Every one of the five tabs (Inbox, Queue, Library, Downloads, Settings) now
  reads its screen title FIRST as a proper heading before any toolbar/options
  button, instead of handing her "Queue options" and the like ahead of the
  name; the Now Playing mini-player bar above the tabs now reads as a single
  group labeled "Now Playing" instead of scattered loose controls. She'd
  normalized waiting a beat for the title and skipping whatever came first
  (Chapter 32)
- The Queue tab now carries an episode count and red badge and announces
  "Queue, N items," matching the Inbox tab's count (Chapter 22), so she can
  tell how deep the queue is from the tab bar without opening it; no stray
  extra number when flicking past (Chapter 32)
- Her Default launch screen choice (Queue, set back in Chapter 9) had quietly
  regressed to always opening on the Inbox; she'd been flicking over to the
  Queue on every cold launch without thinking. This build honors the chosen
  launch tab again (Chapter 33)
- Episode rows now show time on them: "X min left" for an episode she's
  started, or the full length for one she hasn't, in Queue, Inbox, and
  Library. She reads it to plan what fits before a stop (Chapter 33)
- VoiceOver now speaks a brief one-sentence summary of each episode as she
  navigates the rows (after title, show, and time), broader than the
  inbox-only spoken preview from Chapter 17 (Chapter 33)
- The per-podcast inbox cap (Chapter 19) now also caps the Queue: a show
  capped in its Inbox settings (e.g. her thrice-daily news show kept to 1) no
  longer piles up unbounded in the Queue; the oldest auto-queued episodes are
  evicted to keep only the newest few. It never evicts the now-playing
  episode or anything she sent with Play next (Chapter 29) (Chapter 33)
- In Search, Activating a result now opens a preview (description plus recent
  episodes) instead of following on the spot, and Follow is a real toggle that
  flips to Unfollow; this lets Kashe look before she leaps instead of every tap
  adding another show to her pile (the over-subscribing thread, Chapters 1, 8,
  19). Search results announce "result N of M," speak a count when they settle,
  and expose the native iOS VoiceOver vertical scroll bar. She can now Unfollow
  a show straight from an Inbox row swipe (with a confirm), removing the show
  and its episodes without a trip to settings, which finally makes the pruning
  she's put off for years easy. Renata again mentions a show in passing, the way
  she did in Chapter 8. Queue rows now show "X min left" / full length too,
  completing the Chapter 33 time-remaining feature that had missed the Queue
  (Chapter 34)
- The player now surfaces chapters on chaptered shows: the current chapter shows
  under the title and updates as it plays, with Previous chapter / Next chapter
  controls (VoiceOver rotor actions on the artwork that announce the chapter
  name). Activating the chapter name opens a chapter list where each chapter is
  one VoiceOver stop; double-tap plays from there. A rotor action "Skip this
  chapter" / "Include this chapter" deselects a chapter so playback steps over
  it; all chapters play by default and skip choices last only the listening
  session ("It forgets by morning"). Kashe uses it on her long oldest-first
  interview show (Chapter 25) to skip the recurring sponsor/listener-mail
  housekeeping block she'd spent years thumbing past by feel in the dark, and to
  jump straight to the guest. Search results also now count correctly ("result 1
  of N, 2 of N, 3 of N"), with duplicate listings of the same show removed and an
  honest count, finishing the Chapter 34 search numbering (Chapter 35)
- The chapter controls from Chapter 35 worked, but on the MP3 shows Kashe
  actually listens to (chaptered by tools like Auphonic), the list came up
  empty ("No chapters") because AVFoundation doesn't read ID3 chapters out of
  MP3s; she'd quietly filed it as the show not doing chapters or the feature
  only half-working. This build parses embedded ID3 chapters itself, even
  while streaming (reading just the tag, not the whole file) and from the
  downloaded file once saved, so chapters finally appear on her years-old tech
  show. Reinforces her default skepticism ("a thing that works in the demo and
  not in your hands") landing in trust when it actually delivers (Chapter 36)
- The player now shows tap targets for chapter navigation: a Previous chapter
  button to the LEFT of the chapter name and a Next chapter button to the RIGHT,
  on by default. A new Settings > Playback > "Chapter navigation buttons" toggle
  hides them for a cleaner player or for someone who prefers the artwork rotor
  flick; hiding them never removes chapter navigation (the artwork rotor
  Previous/Next chapter actions still work either way). Kashe had been working
  the chapters from Chapters 35/36 by the rotor (find the action, fire it, two
  steps); she tries the buttons, likes the fixed spot, and leaves them on while
  keeping the rotor as the other option. A beat of the app giving her both and
  letting her choose, in character with her independence (Chapter 37)
- From a search-result podcast preview (the look-before-you-leap screen from
  Chapter 34) she can now tap an episode and stream it on the spot, no Follow
  first, nothing added to her library or queue. This completes the order she's
  wanted on the over-following thread (Chapters 1, 8, 19, 34): look, then
  listen, then decide; she played ten minutes of one, decided no, closed it,
  nothing to undo. And feed descriptions that used to render raw HTML (literal
  tags and bracket-clutter where the words should be) now read as clean plain
  text everywhere a description shows, including for VoiceOver; she'd taught
  herself to read around the tag soup (Chapter 38)
- Not every drive is out past signal (Chapter 5); most are just spotty, one bar,
  and when she streams on those weak stretches a buffering dip used to go silent
  and stay silent until she found the phone and pressed play again, both hands
  busy (a wheelchair half into the trunk, Chapter 14). This build makes streaming
  recover on its own after a dip (a manual pause stays paused), and the phone runs
  cooler through a rough-connection stretch instead of the warm brick it became by
  the far end of the route (distinct from the Chapter 15 runaway-loop warmth). She
  notices the recovery once, then stops noticing it (Chapter 39)
- Kashe's Quick Actions had a fixed order she'd set once and never changed, because
  reordering meant dragging a row to a new spot and "a drag you can't see is a drag
  you can't do," so "Play now" sat third or fourth down and she reached past the
  rest. This build puts Move to top / up / down / bottom in the VoiceOver Actions
  rotor on each Quick Actions settings row, so she reorders by flick instead of
  drag; she moves "Play now" to the top so one flick fires her most-used action
  (Chapter 39)
- Inbox and Downloads rows now speak the podcast's name right after the episode
  title (matching the Queue), with the show name as a small caption under the
  title for sighted users. Half her inbox titles episodes like paperwork
  ("Episode 214," "March mailbag"), and she used to sit on a row and guess, or
  open it just to learn whose voice she was about to get (Chapter 40)
- The privacy screen she once audited (Chapter 6) got shorter and truer: the two
  old crash-report and analytics toggles are gone and the copy in onboarding and
  Settings plainly says Earshot collects no data. The rebuilt app (Chapter 22)
  had never been sending anything; the words just caught up. "Fewer promises,
  all of them true" is her kind of screen (Chapter 40)
- Settings has an Appearance section: theme override (Follow System default,
  Light, Dark, High Contrast Light, High Contrast Dark), accent color, and
  layout density (Comfortable or Compact; Compact never shrinks touch targets).
  Kashe picks nothing for herself but files it as an answer for the folks on her
  routes who still read the screen, big and bright (Chapter 40)
- The version is 1.0.0 now, the App Store release candidate line; she recalls
  Renata's "still rough around the edges" from the very first phone call and
  just notices, no text to anyone (Chapter 40)
- The Actions rotor on episode rows had been reading her Quick Actions in
  reverse: after the Chapter 39 reorder put Play now on top, the rotor handed
  it back last, so she reversed her whole Settings list on purpose so the
  rotor came out right side up. That workaround is the unstated cost behind
  Chapter 39's "one flick does the thing she does most." She never reported
  it. This build reads the order as written; her upside-down list came out
  backwards on the first flick, she straightened it to plain order for the
  first time, and it held (Chapter 41)
- The duplicate "Mark as played" that had leaked into the rotor from the
  sighted swipe is gone; said once, like the doubled Remove fix in Chapter 27
  (Chapter 41)
- "Unfollow this podcast" is now the ninth Quick Action, reorderable like the
  rest, with a confirmation dialog, available on Inbox, Downloads, and a
  show's episode list rows (never on search preview episodes); the sighted
  swipe still works with VoiceOver off. She placed it at the bottom of her
  list: a thing that removes a whole show should be a reach, not a reflex
  (Chapter 41)
- She had an unspoken rule about update nights: re-download the drive shows
  AFTER updating, not before, because updates quietly ate the files (rows
  still said Downloaded, but past the last bar there was silence). She never
  reported it, just moved the chore. Downloads now survive updates and the
  update heals the ones already gone hollow, so the rule is retired
  (Chapter 42)
- Inbox, Queue, and Downloads can now be searched in place by pulling down,
  with VoiceOver announcing the match count; she surfaces an episode a client
  mentioned weeks earlier from deep in her queue with three letters instead
  of flicking through the backlog (Chapter 42)
- Sunday night is Kashe's planning night: she works through the whole week's
  inbox at once, deciding what goes to the queue, coffee gone cold by the end.
  She'd been doing it one episode at a time, tap-queue repeated fifteen or
  twenty times some weeks. This build lets her check off a batch of episodes
  in the Inbox (a Select mode with checkboxes) and send all of them to the
  queue in one move, in the order they already sit in the Inbox (Chapter 43)
- Kashe finally started the years-overdue subscription prune (a thread since
  Chapter 8) on a Sunday night, using the VoiceOver rotor's Delete action on a
  show in Library instead of the swipe; the app went blank for a second right
  after she confirmed Unfollow (a crash from the confirm dialog breaking
  .onDelete's same-gesture assumption). She didn't chase it, just filed it as
  "use the swipe instead" and kept working. This build fixes it, rotor Delete
  completes clean on both Library shows and Folders (Chapter 44)
- Kashe turns on "Notify on new episodes" for a show she doesn't want to miss
  the day of; when nothing ever arrived, she assumed the show itself just
  didn't push notifications rather than suspect Earshot, and let it go. The
  real gap was a denied iOS notification permission the app never surfaced.
  Podcast Settings now shows a plain warning and an "Open Settings" button
  when that's the case, so she can actually see and fix it (Chapter 44)

- Kashe had quietly been keeping her long interview show at 1.3 instead of the
  1.5 she actually wanted, because past that the host's voice took on a thin,
  underwater quality; she figured that was just how the recording was, not
  the app deciding what "fast" was allowed to sound like. She notices it fixed
  during an actual visit to Renata's, cuff on Renata's arm for a blood
  pressure reading; even with Renata right there she doesn't mention it, just
  packs up and lets the show run at 1.5 the rest of the route (Chapter 45)
- Kashe uses Voice Enhance (a clarity boost for hard-to-parse voices) on her
  small weekly show, the one she keeps quiet about; it used to silently reset
  to normal stereo every time she switched audio routes (earbuds to Bluetooth
  to the windowsill AirPlay speaker from Chapter 10), and she just re-enabled
  it each time without reporting it. This build holds it through route
  switches. That same show also has a twenty-second jingle intro every week
  that she'd thumbed past by feel; a new per-podcast "Skip intro" setting
  does it for her now (Chapter 46)
- A quiet week (the longest gap in a while) where nothing visible changed while
  the app was rebuilt underneath again, this time for thread safety (the
  Swift 6 concurrency work, distinct from the Chapter 22 SwiftUI rewrite);
  Kashe has no word for it, just notices two small things stop happening: a
  rare crash when she locked her phone mid-episode with the artwork up, and a
  feed bug older than her whole time with the app that occasionally delivered a
  show's episodes out of order (she'd been re-sorting them in her head). New
  detail: Kashe has never let a debt go unpaid, and with Earshot Plus now
  available she pays for the app for the first time rather than keep running on
  Renata's nephew's work free for most of a year; she doesn't tell Renata
  (Chapter 47)
- Kashe's earbuds are single-button: she pinches the left stem once to pause,
  quiet, both hands free for a client's cuff, forty times a day. That one press
  had stopped taking (Earshot went by its own stale idea of whether it was
  already stopped instead of the button's play/pause toggle command), so she'd
  learned to press twice or dig the phone out of her pocket, and filed it under
  "things her earbuds just don't do," not the app. This build hears the button
  the first time. Reinforces the earbuds-in-pocket, hands-busy pattern
  (Chapters 14, 27) (Chapter 49)
- Build 153 is the last TestFlight build before the App Store release: after it,
  Earshot stops being just Kashe, Renata's nephew, and a handful of testers and
  becomes a thing anyone can find. She doesn't know it; the world is about to
  arrive (Chapter 49)
- She carries her phone in a breast/shirt pocket while she works, so she feels
  its warmth against her; on long afternoon drives it used to run hot, which she
  blamed on the sun and the dashboard rather than the app (the app was doing
  background busywork every few seconds all session; build 155 stops it and the
  phone stays cool over an hour-plus listen, place still saved) (Chapter 51)
- Habit that ties to her hands-on care work: she checks a warm thing by pressing
  two fingers flat against it the way she'd feel a client's forehead for fever
  (Chapter 51)
- Her dry, independent line for normalizing friction instead of reporting it:
  "You don't report the weather" (Chapter 51)
- On the 1.1 release-candidate upgrade, Kashe checks the Thursday queue, a
  six-minute playback position, and the downloaded small weekly show; all
  survive. The new VoiceOver-readable Refresh library button gives her a manual
  way to ask for a late news episode instead of waiting and blaming the feed.
  She tells Renata, "The drawers stayed shut. He added a handle" (Chapter 57)
- Kashe distinguishes private sync from making two devices into one: queue and
  position move between them, while a downloaded show stays only on the device
  that downloaded it. Her line to Renata is, "Both copies. Not the same copy"
  (Chapter 62)
- The small player now has a physical home above the tabs that VoiceOver can
  find under Kashe's finger, not only by flicking backward from the tab bar. A
  podcast's episode order is also one reversible choice—oldest to newest or
  newest to oldest—and changing it never starts the show (Chapter 63)
- Kashe tests a large-library upgrade twice: first with the retired build 203
  candidate, then with build 205. The first fix did not hold on later launches.
  Both launches now stay responsive, and she tells Renata, "A door does not
  only have to open once" (Chapter 64)
- Her Thursday client is out past a grain elevator where the cell signal quits
  for good; she reaches it by a gravel road. On Sunday planning nights (Chapter
  43) she used to run a second chore after building the queue: manually download
  each episode for that dead-signal drive, thumbing down the list to confirm each
  "Downloaded" label one at a time, because a show that claims it's there and
  isn't is worse than silence on that road. Auto-download of queued episodes now
  does that chore for her (Chapter 52)
- Her downloads had quietly filled the phone with months of finished episodes she
  never cleared; back in spring she'd deleted a hundred photos to make room and
  blamed the camera. "Delete downloads after played" plus one-tap Clear all
  downloads gave her the storage back (Chapter 52)
- Folders had existed for a while as flat piles (canon since Chapter 44): a few
  she'd named once and never reopened. This build makes them real organization:
  nested subfolders to any depth with a spoken breadcrumb and "Go up one level,"
  assigning a podcast to folders from its own settings, "Add to folder" / "Move
  to folder" on the VoiceOver actions rotor everywhere (Inbox, a show's episodes,
  Downloads, Library), multi-select to file a whole batch of podcasts or episodes
  in one move (count and result spoken), and a folder's own Episodes section for
  hand-picked single episodes. She made a folder for her Thursday route and
  nested inside it (Chapter 53)
- New characterizing habit: she packs her car trunk by feel, every item in its
  own bin (the blood-pressure cuff, the straps, the folded wheelchair from
  Chapter 14), found in the dark because she put it where it goes; she caught
  herself organizing her shows into folders the same way and quietly liked it,
  the kind of thing she'd never say out loud (Chapter 53)
- Her Thursday-route folder becomes a place she listens from, not just a place
  she files things: she filters Inbox and Downloads through it, groups its Queue
  episodes together, hears where playback came from, and checks its listening
  time afterward. The folder has become the route itself, laid out before she
  leaves home (Chapter 54)
- Paul is someone in Kashe's listening circle who has mentioned a podcast to her
  in passing (Chapter 73)
- Kashe asks Siri for practical things while driving between clients. She
  expects the podcast to yield while Siri answers, not compete with it
  (Chapter 74)

## What you can generate

- The next chapter of the story (tied to a specific build's changes)
- A Substack post expanding on a chapter with more context about the feature
- A social media post (short, in Michael's voice, hinting at the story without spoiling it)
- A retrospective post covering multiple chapters as the story grows

When writing a new chapter tied to a build, only write about user-facing changes -- things Kashe would actually notice. Security fixes, dependency updates, and CI changes don't appear in her story.
```

---

## The story

### Chapter 1 — Before Earshot

*Published with the first TestFlight invite*

Kashe almost didn't catch it.

She was on the phone with Renata, half-listening, pulling her coat on to get to her next client. Renata was talking about something her nephew had built. A podcast app. Accessibility-first, she said, whatever that means. Free. Open source. Still rough around the edges.

Kashe said uh-huh the way you do when you're already thinking about the next thing.

She thought about it again that night. She'd been quietly done with her current app for two months. It wasn't broken exactly. It just made her feel like an afterthought. Little things. The kind of things that add up until you stop trusting something.

She found the TestFlight link. She sat with it for a day.

Then she downloaded it.

---

### Chapter 2 — Build 86

*Kashe downloaded Earshot a few days ago. She has too many subscriptions and not enough patience for apps that don't work. You'll hear more about her.*

She'd been using it long enough to stop trusting the Delete button.

It was supposed to clear an episode from her inbox. Sometimes it did. Sometimes it didn't. She'd tap it, the episode would stay, she'd tap it again. And every time, before any of that, a dialog asking if she was sure. She was always sure. That was never the question.

This build fixes that. Delete is gone. The new action is Clear from inbox, no confirmation, and it doesn't touch the audio file -- it just tells Earshot she's done with it. Works the first time. If she wants the episode marked as played at the same time, there's a setting for that now in Inbox settings.

One other thing. Earshot now checks links in show notes before opening them. Only http, https, and mailto get through. Podcasters are generally trustworthy. Not always.

**What to test:**

Open your inbox. Use the actions menu on any episode and tap Clear from inbox. It should disappear immediately, no confirmation, first try, every time. Then go to Settings, Inbox, and turn on "Mark as played when clearing from inbox." Try it again and check that the episode shows as played in your library afterward.

If anything's off, shake your phone to send a bug report.

---

### Chapter 3 — Build 93

*Kashe has been using Earshot for a few weeks now. She's cautiously warming up to it.*

Kashe noticed it first thing in the morning.

She opened Earshot before coffee, phone still on the nightstand. VoiceOver was doing its thing -- time, battery, the usual. Then she switched to Earshot and nothing moved. VoiceOver had parked itself somewhere outside the app and wasn't coming back. Battery percentage. Time again. She swiped right and hit nothing.

She killed it and reopened it. Same thing for a second, then it snapped in and she was in the inbox. Empty. Checking. The usual two-minute wait.

She'd been meaning to say something.

This build fixes the launch focus issue. When you open Earshot with VoiceOver on, focus lands where it should instead of getting stuck on the status bar. And the wait for the inbox to populate is significantly shorter -- the app now fetches your feeds in parallel instead of one at a time. If you follow a lot of shows, you'll feel the difference.

There's also a "Checking for new episodes" state now while the refresh runs, so you know what's happening instead of staring at an empty screen. And if the Library screen ever hits an error, there's a real Retry button. Pull to refresh wasn't working in that state before.

Kashe got through half her morning prep before the inbox was done loading. That used to be the whole morning.

**What to test:**

Open Earshot with VoiceOver on. Focus should land on the inbox or navigation bar right away -- not the status bar. If you were experiencing a launch hang or delay, that should be gone.

Check your inbox. If it's refreshing, you'll see "Checking for new episodes" instead of a blank screen. Your episodes should show up much faster than before, especially if you follow a lot of shows.

If the Library screen ever shows an error, try pulling to refresh or tapping the Retry button. Both should work now.

---

### Chapter 4 — Build 94

*Kashe's been running Earshot through real days now. Then something breaks that actually scares her.*

She was switching between episodes in her queue, tapping the next one up while she grabbed her bag. The app froze. Not slow. Frozen. She force-quit and reopened it, and the episode she'd been thirty minutes into, the one she actually cared about, was sitting in her history marked played. Untouched. Done. Gone.

She knew exactly what that meant. An app deciding things for you. That's the thing she left her last app over.

She started typing a message to Renata. Got halfway through, deleted it, put the phone away. Sent it the next morning instead.

This build fixes both things. Tapping the next episode in your queue no longer crashes. And played status is honest now: nothing gets marked played until you've actually finished it. If the app crashes mid-episode, it picks back up exactly where you left off, not at the end.

**What to test:**

In your queue, tap through to the next episode a few times in a row. It should switch cleanly, no freeze.

Start an episode, let it play for a bit, then force-quit the app. Reopen it. The episode should still show as in progress, not played, and should resume near where you left off.

---

### Chapter 5 — Build 95

*A quieter build this time. Nothing was on fire.*

Kashe has a client out past where her phone gets any signal at all. She'd gotten in the habit of downloading a few episodes the night before so she'd have something for the drive. Except it never quite worked. Earshot would still try to stream first, stall out reaching for a connection that wasn't there, and she'd drive in silence.

This build plays downloaded episodes straight from the file on your phone. No reaching for a connection first. If it's downloaded, it just plays.

She also noticed something smaller while flicking through her queue with VoiceOver. The actions feel the same now wherever she is. Same flick-down options, same "more actions" sheet, whether she's in her inbox, her queue, or browsing a show's episode list. Before, each screen had its own slightly different version of the same menu, and she'd had to relearn it each time.

Nothing to report to Renata this time. Just things working the way they should.

**What to test:**

Download an episode, then turn on airplane mode (or go somewhere with no signal) and play it. It should start instantly, no buffering or stalling.

Compare the actions menu (flick down, or the "more actions" button) in your inbox, your queue, and a show's episode list. They should offer the same actions in the same order everywhere.

---

### Chapter 6 — Build 96

*Earlier, Kashe almost lost an episode to a crash. This build, she goes looking for what Earshot actually knows about her.*

After the queue scare a few builds back, Kashe found herself thinking about it again. Not the bug exactly, but what the app had been doing behind the scenes while it crashed. She went into Settings, into Privacy & History, somewhere she'd never had a reason to look before.

Two toggles sat there, crash reports and anonymous analytics, both on by default. Each had a plain description of what it actually sent. Crash reports: "never contains your podcasts or listening history." Analytics: "never contains search queries, episode titles, or personal data." She turned the analytics one off, just to see. A note said it would take effect next time she restarted Earshot. She force-quit, reopened, checked. It had stuck.

She turned it back on. The trade seemed fair, and now she'd actually checked instead of assuming.

This is also the first build where crash reports go somewhere real. If something like the queue crash from a few builds back happens again, Earshot can tell us about it automatically, device and OS info only, never podcasts or listening history.

**What to test:**

Open Settings, then Privacy & History. Read through the crash reports and analytics descriptions.

Turn one off, force-quit and reopen the app, and confirm it stayed off.

If you're comfortable, leave crash reporting on. It helps catch bugs like the queue crash automatically.

---

### Chapter 7 — Build 97

*Kashe just turned crash reporting back on. Then two things broke at once.*

She updated right after that last build, crash reporting freshly back on, feeling good about it. Earshot got stuck on its loading screen. She waited. Force-quit, reopened, still stuck, now with "Something went wrong" and nothing to do about it. No retry, no reset, nothing.

She had a route that needed her queue that morning. So she did the thing she really didn't want to do: deleted the app and reinstalled it. Subscriptions, queue, listening history, all of it, gone.

Re-subscribing to her shows, she hit a second thing. Opening a show's page, VoiceOver said nothing, no show name, nothing to tell her where she'd landed. And swiping back from the Back button put her on a silent, unlabeled stop before anything else.

This time she didn't wait three days. She texted Renata that night: tell your nephew two things broke.

This build fixes the update problem at the root, so the kind of database update that got stuck before now runs safely. And if something ever does go wrong, there's a "Reset local data" option so you're not stuck staring at an error with no way out. Podcast pages now announce the show's name as soon as they open, with no silent stop near the top, plus a new "Refresh podcast" button if you want to manually check for new episodes.

**What to test:**

If you update from an older build, the app should open normally, no stuck loading screen.

Open a podcast's page. VoiceOver should announce the show's name right away, with no silent or unlabeled stop near the top.

Look for a "Refresh podcast" button on the podcast page and try it.

You shouldn't need this, but if Earshot ever gets stuck again, check Settings for a "Reset local data" option.

---

### Chapter 8 — Build 99

*Kashe's subscription list has gotten a little out of hand. This build gives her a faster way to check it.*

Renata mentioned a new show she'd started, the kind of casual "you should check this out" that usually means another subscription Kashe forgets about within a week. Except this time Kashe wanted to check something first: had she already subscribed to this one and forgotten, like half the others?

Her All Podcasts list is long. Long enough that finding one show meant dragging a finger down a list for a while, swipe after swipe, hoping she'd recognize the name when it came around.

This build adds an alphabet index along the edge of All Podcasts. One VoiceOver stop. Swipe up or down and it moves letter by letter, announcing the letter and how many shows start with it, jumping the list to match.

She found the show. Already subscribed, months ago, completely forgotten.

She didn't message Renata about it. But for the first time, she thought about actually going through that list and cleaning it up. Maybe next week.

**What to test:**

Open All Podcasts with VoiceOver on. Find the alphabet index along the edge, it should be a single stop, not one per letter.

Swipe up and down on it. Each swipe should announce a letter and how many podcasts start with it, and the list should scroll to match.

Swipe past Z or back past A. It should announce that you've hit the end instead of going silent.

With VoiceOver off, tapping a letter directly should still jump the list to that letter.

---

### Chapter 9 — Build 100

*Kashe's routine hasn't changed. Earshot has, just a little.*

Most mornings, Kashe's routine is the same. Queue up the night before, headphones in, out the door. But every time she opened Earshot cold, it landed her on her library, the full list of shows, and she had to tap over to her queue. One extra tap, several times a day, every day.

After the alphabet index worked exactly the way she'd hoped, she actually messaged Renata back this time. Not a complaint. A thank you, and a small ask: tell your nephew it's working great. One more thing though, can it just open to my queue?

This build adds that. Settings now has a General section with a "Default launch screen" choice: Inbox, Queue, Library, or Downloads. Kashe picked Queue. Now every cold launch drops her right where she left off.

While she was in Settings, she noticed something new near the bottom: Send Feedback. She tapped it on a whim. Her email app opened with the subject already filled in, Earshot Feedback, with the version and build number right there. She didn't write anything this time. Just good to know it's there, for when she needs it.

**What to test:**

Go to Settings, then General, then "Default launch screen." Pick something other than Library, like Queue or Inbox. Force-quit Earshot completely, then reopen it. It should open directly to the screen you picked.

Go to Settings, scroll to the bottom, and tap Send Feedback. Your email app should open addressed to michael@payown.media with a subject line like "Earshot Feedback (v0.1.0+100)," matching the version in Settings, Version. If you don't have an email app set up, Earshot should show a message with the email address instead.

---

### Chapter 10 — Build 101

*Kashe's evenings are hers. Tonight, a new icon shows up in the player.*

Most nights her hands are busy with something and the earbuds keep tugging loose every time she leans over. She'd been meaning to try the little speaker on the windowsill, the one a client's family gave her last year that she never got around to setting up.

She opened the player and there was a new icon next to Close, top right. She swiped to it. "AirPlay." She'd heard the word before, never really known what it did. Double-tapped.

A list popped up. Her speaker was on it. She picked it.

The podcast kept playing, just from across the room now instead of her ears. She set the phone down and let it run while she worked.

She's not sure yet if this is something she'll use every night or forget about in a week. But it worked, first try, which is more than she expected.

This is a first pass at AirPlay support. If something about it feels off, routing, audio quality, the controls while it's connected, that's exactly the kind of thing worth flagging now.

**What to test:**

Open the player and look for a new AirPlay icon next to Close, top right (iOS only, it won't show on Android). With VoiceOver on, swipe to it, it should announce "AirPlay," and double-tap to open the system AirPlay picker. Pick a speaker or AirPlay-capable TV and confirm playback switches over cleanly.

While connected, check that Now Playing info, lock screen controls, and the sleep timer all keep working. Switch back to your phone's speaker mid-episode and confirm it's smooth, no stall or crash.

This is the first pass at AirPlay, so if anything feels rough, hard to find with VoiceOver, audio cutting out, controls not responding while connected, let us know.

---

### Chapter 11 — Build 102

*Now that Earshot opens straight to her queue, Kashe's paying more attention to how it's put together.*

Since the app started opening to her queue, Kashe had been thinking about it as a real list, something to organize, not just whatever landed there. She turned on "Group by podcast." It keeps each show's episodes together, which makes it easier to plan: knock out the short news shows first, save the long interview for the drive with no signal.

One evening she wanted to move a shorter episode ahead of a longer one from the same show, so she'd finish it before her next stop. She flicked to "Move up" on the actions rotor. Nothing happened. Tried again. Still nothing.

So she moved it to the very top of the whole queue instead. That worked, but now it was ahead of everything, not just the other episode from its show. She nudged it back down a couple of times, trying to land it where she wanted. Closer. Not quite.

She didn't message Renata about it. It felt like a fiddly thing she'd just work around. A few episodes deep into working around it, she gave up and listened in whatever order it landed.

This build fixes "Move up" and "Move down" so they move an episode within its own show's group, not the whole queue. Same actions, same rotor flicks. They just go where she expects now.

**What to test:**

Turn on "Group by podcast" on the Queue screen. With a queue that has episodes from at least two shows mixed together, pick a middle episode in one show's group and use the actions rotor to "Move up" or "Move down."

Confirm it moves within that show's group, the announcement should give its new position within the group, and it doesn't jump over to a different show's spot.

---

### Chapter 12 — Build 103

*Kashe's gotten comfortable with "Group by podcast." This build smooths out moving around it.*

Grouping her queue by show had become the way Kashe ran her mornings. But navigating it by heading with VoiceOver, jumping show to show, sometimes lost her. Expand one group and the headers below it would slip out of reach, like they weren't there anymore.

And moving a whole show up or down the queue meant the same per-episode nudging from a few builds back, just more of it. She wanted to send a whole show to the bottom for the day and couldn't, not in one move.

This build fixes the heading navigation so expanding a group no longer hides the headers under it. And it adds group-level moves: on each show's header, the actions rotor now has "Move group to top," "up," "down," and "to bottom." The group counterpart to moving a single episode.

She sent her long-form show to the bottom with one flick and got on with her day.

**What to test:**

Turn on "Group by podcast" with episodes from a few shows. Navigate by heading with VoiceOver and expand a group, the headers below it should stay reachable, not disappear.

On a show's group header, open the actions rotor. You should find "Move group to top," "Move group up," "Move group down," and "Move group to bottom." Try each and confirm the whole group moves as a unit.

---

### Chapter 13 — Build 104

*Kashe's queue has gotten longer, and so has her list of "look that up later."*

A host mentioned a tool partway through an episode, said the link was in the show notes, and Kashe filed it away the way she files most things: for later, which usually means never.

This time she remembered. She found the episode in her queue, opened the player, and tapped Show notes. Before, nothing told her it had worked, just whatever was in there, waiting to be found by accident. This time VoiceOver said it plainly. "Show notes, expanded." Then "Show notes expanded," again, just to be sure.

She swiped through. Found the link, tapped it, her browser opened. Good.

Getting back was the part she'd dreaded. Last time she'd had to swipe backward through everything to find the toggle again. This time, past the last line of text, there was a button: "Collapse show notes." She tapped it. "Show notes collapsed." Done. Back to the episode controls, right where she needed to be.

She didn't think about it again. Which is the point.

**What to test:**

Open the player for an episode with show notes and activate "Show notes." VoiceOver should announce "Show notes expanded" and land you near the top of the notes, not back up at "Close player."

Swipe forward through the show notes. After the text, you should find a "Collapse show notes" button. Activate it - VoiceOver should announce "Show notes collapsed" and take you back to the player controls.

---

### Chapter 14 — Build 105

*Kashe's hands are always busy. This build meets her there, and helps a friend come over from another app.*

The thing Kashe does most with Earshot isn't tapping a button. It's pausing. A client's blood pressure cuff, a seatbelt, wrestling a wheelchair into her trunk, every one of those needs both hands, and every one of those is a moment she wants the audio to stop without hunting for a control.

This build adds magic tap. A two-finger double-tap anywhere in the app toggles play and pause and tells her which it did, "Playing," "Paused," or "Nothing playing." No need to be on the player screen. No need to find a button. It took her about a day to stop reaching for the button out of habit.

The other half of this build came from her Tuesday route. The woman there finally switched to Earshot for real, years of shows in her old app. Kashe walked her through the export. Earshot showed up in the share sheet, she tapped it, and a whole library moved over in under a minute, this many added, the rest already there.

Kashe's started recommending Earshot without the asterisk she used to add.

**What to test:**

Start something playing. Two-finger double-tap anywhere in the app, it should toggle play and pause and announce "Playing" or "Paused." With nothing playing, it should say "Nothing playing."

If you have an OPML file from another podcast app, open it and choose Earshot from the share sheet. Your shows should import, with a count of how many were added versus already subscribed.

---

### Chapter 15 — Build 106

*A handful of fixes this time. The phone getting warm, a Done button that stranded people, and a couple of smaller things Kashe had stopped noticing.*

The woman on Kashe's Tuesday route texted a few days after her import. Everything came over fine, but she'd gotten stuck in a settings screen and couldn't get back out, mentioned it twice. Kashe tried it herself, imported a backup from Files, tapped Done, and landed right back in a settings screen instead of her library. She texted back one word: fixed, once this build went out.

This build sorts out a cluster of things:

The app could get warm and even crash about a minute into an episode when nothing was queued up next. That's gone now, a runaway loop in the background got shut off, and future crashes like it will actually get reported.

The Done button after importing now drops you on your real home screen, the launch screen you picked, instead of stranding you in Settings.

Magic tap finally says "Playing" when you resume, it had been silent on resume since it landed, and Kashe had just assumed that was how it worked.

And clearing your queue now returns everything to your inbox the next morning the way it should, nothing quietly lost.

She noticed the phone wasn't getting warm on her route anymore. She couldn't say exactly when that started. It just wasn't a thing anymore.

**What to test:**

Play an episode with nothing queued after it and let it run past the one-minute mark, the app should stay cool and stable, no crash.

Import an OPML file, then tap Done, you should land on your default home screen, not a settings screen.

Resume a paused episode with magic tap (two-finger double-tap), it should say "Playing." Clear your queue and check that those episodes return to your inbox.

---

### Chapter 16 — Build 107

*The one thing that almost made Kashe leave, back at the start, happens again. This time she stays.*

Kashe updated between clients, sitting in her car, a Tuesday. Reopened the app and the player was empty. She found the episode in her inbox, hit play, and it started over from zero. About thirty minutes of listening, gone.

This was the exact thing from way back that she'd almost left over. An app losing her place, deciding things for her.

But she didn't delete it this time. She texted Renata that afternoon, faster than she used to report anything: lost my spot after the update, thirty minutes gone, tell your nephew.

This build fixes it at the root. An episode you're in the middle of keeps its place across an update, it won't come back marked played and reset to the start. A couple of related things came along with it: finishing the last item in your queue now stops instead of looping back to the beginning of it, and an alarm going off mid-episode pauses and then resumes when you dismiss it, while pulling your earbuds stops the audio instead of blasting it out the speaker.

When it's done, it's done. When you're interrupted, it waits for you.

**What to test:**

Start an episode, get a few minutes in, then update or fully restart the app. The episode should still be your now playing, still in progress, and resume near where you left off, not back at zero, not marked played.

Let the last episode in your queue finish, it should stop, not repeat from the beginning. If an alarm fires mid-episode, it should pause and resume on dismiss. Pulling your earbuds should stop playback, not switch to the speaker.

---

### Chapter 17 — Build 108

*A quiet show went quiet for weeks, and Kashe almost gave up on it. Turns out it was never the show.*

Kashe has a small show she keeps quiet about, two people talking, about once a week. It had gone silent in her inbox for weeks. She figured they'd gone on hiatus and nearly unsubscribed. Then after this update, new episodes came back, and she found a few she'd missed sitting in the show's episode list. Something on her end had quietly decided those didn't count as new.

This build fixes that at the root, one episode with a strange future date had poisoned how the app tracked what was new for that show, and there's a repair step so shows already caught by it heal themselves.

Four more things came with it:

Going through her inbox each morning, VoiceOver now reads a short line about what each episode is, after the title, show, and length, before she even opens it. She kept one she'd have skipped on the title alone.

Opening show notes now announces "Show notes" and exposes the title as a heading, so when she wants the rest, it's structured.

The plus and minus chevrons on the sleep timer are big enough to catch on the first tap now.

And removing the next episode in your queue no longer plays it anyway, pull it, it's gone.

**What to test:**

If a show stopped showing new episodes for you, check it after updating, missed episodes should return and new ones should come through normally.

In your inbox with VoiceOver, listen past the title, show, and length for a short description of each episode. Open show notes and confirm it announces "Show notes" with the title as a heading. Try the sleep timer's plus and minus buttons, they should respond on the first tap. Remove the upcoming episode from your queue and confirm it doesn't play.

---

### Chapter 18 — Build 109

*Kashe's mornings have a tight margin. This build hands a minute of it back.*

Coffee, queue check, out the door before the first client. That's the window. And for a while there's been a hitch in it: open Earshot cold and the inbox badge shows a number right away, but the list under it isn't tappable yet. She'd tap, nothing. Tap again. Wait.

She'd filed it under the price of having too many shows, the same way she files most small friction, and worked around it. Open the app, set the phone down, pour the coffee, come back to it. By then it was usually ready.

This build clears that. The inbox is usable the instant it appears, no dead first minute on a big library.

She noticed it the way you notice a sound stopping. The coffee routine still works. She just doesn't need it as a stall anymore.

**What to test:**

If you follow a lot of shows, force-quit Earshot and open it cold. The inbox should be tappable as soon as it shows up, you should be able to open the first episode right away, no dead period where taps do nothing.

---

### Chapter 19 — Build 110

*Kashe's been meaning to clean up her subscriptions for years. This build does it with her, one show at a time.*

The over-subscribing thing has been with Kashe the whole way, every show someone mentions, subscribed just to try, never cleaned up. She's joked about it, put it off, thought about it on a slow morning and let it go.

This build finally pays it off, not by deleting anything, but by letting her tell each show how much of it stays in her inbox.

She has a news show that posts three times a day. By the time she's driving, only the latest one matters. Now she can cap that show to just the latest, or set an age limit so yesterday's news doesn't greet her this morning. There's a global default too, but she left it off and tuned the noisy shows by hand. That's more her speed, hands-on, show by show, no blanket rule.

Nothing gets deleted. Trimmed episodes stay in the show's list if she wants them. And nothing she's played, started, or queued gets touched, the half-finished episode she fell asleep to is right where she left it.

Two smaller things came along. "Remove from queue" on the episode that's currently playing now finishes it and moves on cleanly. And that small weekly show she keeps quiet about re-posted a corrected episode, and this time it found its way back to her inbox instead of vanishing.

One more, caught on a real device: VoiceOver now speaks the confirmation when you save an inbox-limit setting. It used to get cut off as the picker closed.

**What to test:**

Open a show's settings and look for inbox limits, a count cap (keep just the latest few) and an age limit (drop anything older than a day or so). Set one on a show that posts a lot.

Confirm older inbox episodes for that show get trimmed, but they stay in the show's full episode list, and anything you've played, started, or queued is left alone. There's a global default in Settings if you want one. When you save a limit, VoiceOver should speak the confirmation, not cut off as the picker closes.

---

### Chapter 20 — Build 111

*Two features, one idea: the audio is hers to take, and the playback does what she says and nothing else.*

For about two years Kashe kept a second app installed for one job, pulling an episode out as a plain audio file. Download it in her podcast app, hand it off to that one, rename it from whatever-ep-number into something a person could read. She needs a file now and then for someone who won't install a podcast app, a client, someone on her route.

This build does it itself. From an episode's actions: Export audio file. Share sheet, save to Files, AirDrop it, send it to another device, already named "Show - Episode." If it isn't downloaded yet, it downloads in the background and shares when it's ready. Cellular asks once.

She deleted the two-year-old backup app that night. The same way she left her old podcast app at the very start, when something finally did the thing she'd been working around.

The other half is about her nights. She listens in bed and drifts off, and the queue used to roll on without her, some nights jumping back to the top while she slept. Now there's a one-off "Stop after this episode" in the player. Turn both Continue switches off and it stops after the current episode, full stop. And the queue shows the episode that's playing right in place, marked "Now playing," instead of pinning it to the top, so it advances to the item below it, not back to the head.

All she wanted was for it to do what she said and nothing else.

**What to test:**

On an episode, open the actions and choose Export audio file. The share sheet should open with the file named "Show - Episode," save it to Files or AirDrop it. Try it on an episode you haven't downloaded, it should download in the background and share when ready, asking once on cellular.

In the player, try "Stop after this episode" and confirm playback stops after the current one. Turn off both Continue switches and check the same. In the queue, the now-playing episode should sit in place marked "Now playing," and playback should advance to the item below it, not jump to the top.

---

### Chapter 21 — Build 112

*The thing Kashe touches most, all day long, finally gets out of her way.*

The bottom tabs, Inbox, Queue, Library, Downloads, are the part of Earshot Kashe uses more than anything else. Dozens of times a day. Between clients, at red lights, phone half out of her pocket, not looking at it.

For a long time every tap came with a mouthful: "Inbox, Tab 1 of 4, button." She'd stopped hearing it, the way you stop hearing a rattle in the car. It was just the sound the app made. She never reported it. It worked, and she'd normalized the friction.

This build cleans it up. Now it's "Inbox, 3 new." The tab she's on says "selected." No "button." No "Tab N of 4." The count spoken once, not buried in extra words.

The honest detail: VoiceOver speaks a clean label and "selected," but not the literal word "tab," that's just how iOS handles it. In practice it's faster and quieter, which is the whole point when you're hitting it all day without looking.

She didn't notice it the way you notice a new feature. She noticed it the way you notice a rattle finally gone.

**What to test:**

With VoiceOver on, move across the bottom tabs. Each should read its name and, for tabs with a count, the count spoken once, like "Inbox, 3 new." No "button," no "Tab N of 4."

The tab you're currently on should announce "selected." Moving between tabs should feel quicker and less wordy than before.

---

### Chapter 22 — Build 118

*Kashe comes home from a wedding to an empty app, decides not to panic, and gets everything back — then notices a small old annoyance has quietly been fixed too.*

What she'd leave out is the tall, cute stranger who talked her onto the dance floor "for one song," and how one song became however many it takes to lose track, and how the open bar did the rest. She does not dance. She danced. There's a great-aunt who'll bring it up at holidays for years.

She got home, charged her phone, and opened Earshot. The app was there. Her shows were not. Her inbox was empty. The shelves were bare.

She didn't panic. She did the thing she always does first, which is assume she broke something and go looking for what. Closed it. Opened it again. Same empty shelves. Same quiet inbox. She thought about texting Renata and then didn't, because she wasn't ready to say out loud that she'd lost everything.

By the next morning it was back. All of it. Her shows in the right order, her inbox with the episodes she hadn't played yet, her position saved on the long one she'd been working through for a week. The app had just needed another launch to find where it had put things.

She texted Renata: "tell your nephew the app lost my stuff and then found it again." A pause. Then: "I'm choosing to be impressed."

The artwork loads instantly now. She noticed that the way you notice a sound stopping.

And there was one more thing. She's used this app long enough that some of its labels had turned into furniture. The play button was one of them. For a while VoiceOver read it as "Play or Pause Playing," a little knot of words she'd stopped parsing entirely. She just tapped it and listened for whether the audio started or stopped.

Now it says "Play" when it means play, and "Pause" when it means pause. That's all. It's a small thing. It is absolutely a small thing. But she was the one who'd mentioned that exact label to Renata months ago, half a complaint and half a shrug, so this one lands a little differently than the rest.

The inbox count moved too. It used to live only on the heading, so she'd have to open the inbox to find out how much was waiting. Now the tab itself carries the number. She can tell from the tab bar whether there's one thing or eleven without going in to look.

It's a little thing, again. But the app feels like it knows what it's doing when it tells her that before she asks.

**What to test:**

If you upgraded from an older build and your inbox or library looked empty, open the app and give it a moment. It should find your shows on this launch. Email michael@payown.media if anything is still missing.

Play an episode and listen to what VoiceOver says when you tap the play/pause button. It should say "Play" when paused and "Pause" when playing. Report anything that still reads "Play or Pause Playing."

Check the Inbox tab in the tab bar. It should show a count when you have unplayed inbox items, and no number when the inbox is empty. VoiceOver should announce it cleanly (you'll hear the number as part of the tab).

---

### Chapter 23 — Build 119

*At the wedding she had to wait in the dark and hope.*

The night everything vanished and came back (the wedding, the bare shelves, the next-morning relief) taught her one thing she didn't love: when it went sideways, all she could do was close the app and hope the next launch sorted it. It did. But hope isn't a setting.

This build puts one in. Down in Settings there's a Data section now, with a row that reads Import older data. It tells her where she stands: imported, and the date it last ran. If something from the old version didn't make it across, that's the button that goes back and gets it, on her say-so.

She found it the way she finds everything, looking for something else. Her shows were all there, her queue the way she left it, the long one she'd been a week into still sitting right where she'd stopped. After the wedding she'd half-braced for another empty-shelf morning. It didn't come.

What stayed with her was that the row was there at all. At the wedding she'd had nothing to do but wait. Now there's a door, and it's hers to open.

She'd put it the way she puts most things, if she put it to Renata at all: she doesn't need the app to be perfect. She needs to not be stuck in the dark when it isn't.

**What to test:**

Open Settings and find the new Data section. There should be a row called Import older data showing your status: not imported, imported on a date, or import failed.

Tap it and run the import. If your shows, your queue, or your place in an episode didn't fully come across from an older version, this should pull them back. Run it twice if you like. It won't double up your shows or your queue. VoiceOver should tell you how it went when it finishes.

We changed how your saved place is handled this build, so upgrading won't move it backward. If you ever do see your place jump back on its own, that's a bug now, email michael@payown.media.

---

### Chapter 24 — Build 122

*Kashe finally moves her own backlog into Earshot, braces for the worst part, and finds something already waiting for her on the other side.*

Kashe had a list she'd never moved. Years of shows in the app she used before this one, the kind of library you build when you never delete anything. She knows that's a problem. It's also her whole personality, so she's made her peace with it.

She'd put off bringing it over because she knew the shape of the bad part. Get the file out of the old app, get it into Earshot, then sit through the stretch where the screen does something and VoiceOver tries to keep up and mostly trips over itself. A hundred shows announcing themselves one after another while she waits to find out if any of it took.

This time she opened the file and there Earshot was in the share sheet, no detour. She picked it. And instead of the usual scramble, the app just told her where it was. Importing, this many of that many, one clean line she could check and move past. No flood. No stutter. When it finished, it said so plainly, and the shows were all there.

Then came the part she didn't expect. She opened her inbox bracing for nothing, that empty hallway you get right after a big import, all those shows and not one thing to actually play. Go dig, the old apps used to say. Instead the inbox already had something in it. The last few episodes of each show she'd just brought over, sitting there, ready. She'd moved her whole library and landed on something she could press play on right then, in the car, before her first client.

She poked at the rest while she had it open. Started typing the name of a show that wasn't on her old list, one she'd been meaning to find, and the results were filling in before she'd finished the word. That used to mean a pause, a held breath, a wonder whether it had heard her. Now it just kept up.

One small thing made her smile. The button doesn't say Subscribe anymore. It says Follow. She'd never minded Subscribe, exactly. But Follow is the truer word for what she actually does, which is keep an ear out, not sign a contract. Small thing. Right word.

She didn't text Renata about any of it. She just had something playing, which is the whole point.

**What to test:**

If you have an OPML file from another podcast app, open it and choose Earshot from the share sheet. You should see a clean progress screen with a running count, this many of that many, instead of the screen freezing or VoiceOver stuttering through every show. When it finishes, it should tell you how many came in.

After the import finishes, open your inbox. It should already have the most recent few episodes of the shows you brought in, something you can play right away, not an empty inbox you have to go digging through.

If you are new and setting up, look for the option to bring your shows in by OPML right during onboarding, before you've added anything by hand. The same inbox seeding applies, you should land on episodes ready to play, not a blank inbox.

Search for a show by name and watch the results fill in as you type. They should come up fast, without a long pause after each keystroke.

Anywhere you'd add a show, the button now says Follow instead of Subscribe. It does the same thing. If you spot a leftover Subscribe anywhere, email michael@payown.media.

### Chapter 25 — Build 123

*Kashe set her queue to group by show a long time ago. It never quite stayed set. This build makes it stick, gives the headings more to do, and lets her say how far playback should roll on its own.*

Every morning started the same way, and Kashe had stopped noticing the extra step.

Open Earshot, land on the queue, flip grouping back on. She'd set "Group by podcast" so long ago she couldn't tell you when. It was how she ran her mornings, news shows stacked together, the long interview saved for the drive. But every cold launch handed her back a flat list, one long run of episodes with no seams, and she'd turn grouping on again before she could plan anything.

She'd tried fixing it the obvious way once. There was a switch for it down in Settings, the same thing by another name. She turned it on and nothing happened. Off, on again. The queue did what it wanted regardless. So she filed it where she files things like that, under not worth the fight, and went back to flipping it on by hand each morning. One more part of the routine, like the coffee.

This build is the one where it stays.

She flipped grouping on, and VoiceOver said it plain: "Queue grouped by podcast." Then she did the thing she'd taught herself not to expect. Closed the app, opened it cold, landed on the queue. Still grouped. Her shows still in their own little stacks, right where she'd left them. She checked the switch in Settings out of old habit, half expecting it to argue with the queue the way it always had. It didn't. Both of them said the same thing now.

It's a small one. She knows it's a small one. But it's the kind of small she'd been paying for every single morning, a few seconds and a little friction she'd quit counting. Now the app remembers what she told it the first time, so she doesn't have to keep telling it.

Now that it held, she started living in it more than she used to. The headings stopped being just dividers and turned into where she runs the queue from.

There used to be a little button on each show's heading, just to play that whole show. It's gone now, folded into the actions rotor where the move options already live. She flicks down on a show's name and they're all right there: play the group, sort it newest first, sort it oldest first, shuffle it. Four ways to handle a whole show without touching a single episode.

Her news show, the one that posts three times a day, she sorts newest first so the latest sits on top where she wants it. The long interview show she's been saving, oldest first, so it plays in the order it came. And there's a backlog show she dips into with no plan at all, so she shuffles that one and lets it surprise her. None of them start playing when she sorts or shuffles. They just rearrange and say so, "Sorted newest first," "Shuffled," and she decides when to press play. Play group is the only one that starts the audio, pulling the show to the front and going.

One more thing turned up in Settings, and it fit the rest. There's an Auto-advance section now, two switches, both on the way the app had always quietly behaved. One keeps playback rolling after an episode ends. The other keeps it rolling after a whole show's queued episodes run out, on into the next show in line.

She'd never had a name for that second one. She just knew the nights it happened, drifting off to one show and waking to a different one entirely, a voice she didn't recognize talking about something she'd never queued. Now she could tell it to stop when a show ran out instead of wandering into the next. She left the first switch on and turned the second one off.

The one-off "Stop after this episode" is still right there in the player, separate from both switches, for the nights she only wants one more thing and then quiet. Nothing about it changed. It just has company now.

She flipped grouping off once more, just to hear what it would say. "Queue ungrouped." Fair enough. Back on, and out the door.

**What to test:**

Open your queue and turn on "Group by podcast." With VoiceOver on, you should hear "Queue grouped by podcast" when it turns on and "Queue ungrouped" when it turns off.

Go to Settings and find the "Group queue by podcast" toggle. It should already match what you just set on the queue. Flip it there, then go back to the queue. The queue should match. The two should always agree.

Leave grouping on, move around the app, and come back to the queue. Then force-quit Earshot and open it cold. Your queue should still be grouped. You shouldn't have to turn it on again.

Do the same with grouping turned off. It should stay off across navigation and relaunch.

In a grouped queue, put VoiceOver on a show's heading and open the actions rotor. You should find four actions: Play Group, Sort Newest First, Sort Oldest First, and Shuffle Group. There's no separate "Play group" button anymore. It lives in the rotor now.

Try Sort Newest First, then Sort Oldest First. The show's episodes should reorder within the group, and you should hear "Sorted newest first" or "Sorted oldest first." No audio should start. Try Shuffle Group. The group should shuffle to the front of the queue and announce "Shuffled," again with nothing playing.

Try Play Group. It should bring that show to the front of the queue and start playing.

Go to Settings and find the new Auto-advance section with two switches, both on by default (the behavior you already have). "Continue after episode ends" keeps playback going to the next item when one finishes. Turn it off and playback should stop after every episode. "Continue after group ends" keeps playback rolling from one show into the next when a show's queued episodes run out. Turn it off and playback should stop at the end of a show instead of rolling into the next one.

The one-off "Stop after this episode" in the player is separate from both switches and unchanged. It should still stop after the current episode no matter how the Auto-advance switches are set.

### Chapter 26 — Build 124

*Kashe opens the app to a current inbox instead of yesterday's, stops tripping over a loose number by the tab bar, and finally gets to put her giant library in an order she can use.*

For a while, opening Earshot first thing meant getting yesterday. The same episodes she'd already seen, nothing new on top, even though she knew three of her shows had posted overnight. She'd pull down to refresh and wait, or just shrug and figure the new ones would turn up by lunch. They usually did, eventually, on their own clock.

This build, she opened it and the new ones were already there. No pull, no waiting. The app had caught up the second she came back to it, which is all she'd ever wanted it to do.

Then there was the small thing she'd stopped noticing. Flicking across the bottom row, Inbox over to Queue, VoiceOver would land on the Inbox tab, say the count, and then catch for half a beat on the number again. Loose. By itself. Like a coin that fell out of the sentence. She'd taught herself to flick past it. This time it wasn't there. Inbox, then Queue, clean, the count said once where it belongs.

The big one was the Library. Hers is enormous, and she knows it, and we've been over that. It had always come back in the order she added things, newest follow up top, which meant a show she'd had for years lived somewhere in the middle of a list she couldn't really scan. Now there's a Sort button up top. She set it to alphabetical and the whole shelf fell into an order she could move through by letter.

One show made her laugh. The Archers, an old one, filed under A. Not T. The app had the sense to skip the The. That's the right call. She'd have done it the same way.

There's a second way to sort too, by last published, the shows with the newest episodes riding on top. She tried it and her three-times-a-day news show jumped to the front while the ones that had gone quiet sank to the bottom. Two ways to look at the same shelf, and she got to pick. She thought about the woman on her Tuesday route, the one she'd helped move a library over, who'd asked her once how she ever found anything in a list that long. Now there's an answer that isn't just keep scrolling.

She set it back to alphabetical and left it. Opened her inbox one more time, current as of a minute ago, and pressed play before the first client.

**What to test:**

Leave Earshot closed for a while, ideally fifteen minutes or more, and best of all when one of your shows tends to post. Open it back up. New episodes should already be in your inbox without you pulling down to refresh. Open it again right away and it should not refetch every single time.

With VoiceOver, put focus on the Inbox tab and listen for the count. Then flick right toward Queue. You should go straight to the Queue tab with no extra stray number in between. The count is still spoken once, on the Inbox tab itself.

Open your Library and find the new Sort button at the top. Alphabetical should order your shows A to Z, and it should file "The Archers" under A, skipping a leading The, A, or An. Last published should put the shows with the newest episodes on top.

Switch the sort, force-quit Earshot, and open it cold. It should stay where you set it. With VoiceOver the Sort button tells you the current order, and choosing one announces "Sorted by" and the order you picked.

### Chapter 27 — Build 125

*Kashe keeps living in the grouped queue from Chapter 25, and this build finally lets her hand-order it without leaving VoiceOver. Her earbuds learn to skip the way she means, too.*

The grouped queue stuck (Chapter 25), so she'd been running more of her day out of it. Stacks of shows, headings she could act on. What she couldn't do, until now, was nudge things by hand.

Say her news show had four queued and she wanted today's interview ahead of yesterday's recap. She'd flick the rotor on the episode and find, well, not much. Play it, open the notes, remove it. That was the list. No move up, no move down. And remove sat there twice, the same action said back to back, like the app had a stutter. She'd learned to ignore the second one.

This build gives the episode somewhere to go. Flick down on a queued episode inside a grouped show and there's Move up and Move down, and they keep her inside that show. Move one down and it trades places with the next episode from the same show, stepping over the other shows in between like they aren't there. Her interview show stays her interview show. Nothing leaks across.

And the doubled remove is gone. One Play, one Remove from queue, one Open show notes, plus the two moves. Each thing said once.

The headings got the same idea, one level up. On a show's name she already had play, sort, and shuffle (Chapter 25). Now there's Move Group Up and Move Group Down, so she can take a whole show, every queued episode of it at once, and lift it above the next show or drop it below. The block moves together, and VoiceOver lands her right back on the heading she moved, so she can move it again without going to look for it. She pulled her morning news show to the top of the queue in two flicks and left the long stuff underneath.

Then the part that has nothing to do with the queue and everything to do with how she actually listens. Her earbuds. Hands full, phone in a pocket, she'd reach up to skip past an ad and instead the whole episode would vanish and a different one would start. The skip press was getting read as next track. So she'd quit using it and just sat through the ads.

Now the skip on her earbuds skips. Forward jumps ahead inside the episode, back jumps back, same as the buttons on screen. It stays in the thing she's listening to. For someone who runs the app by feel, from a pocket, between two clients, that's the one she'll feel every single day.

One last quiet thing. That subscription list she'd helped Renata carry over on a Tuesday, the OPML file, opens straight from Files now instead of stalling out. If someone hands her their shows, she can take them in a tap.

She moved her news show to the top, skipped past an ad without looking, and went in.

**What to test:**

Turn on Group by podcast in your queue. With VoiceOver, put focus on a queued episode that has other episodes from the same show, and open the actions rotor. You should find Move up and Move down, and you should hear Remove from queue only once, not twice.

Try Move down. The episode should swap with the next episode from the same show, skipping over episodes from other shows. Move up should do the reverse. On the first or last episode of a show, the move should do nothing and stay silent (no false "Moved" announcement).

Put VoiceOver on a show's heading and open the rotor. Along with Play Group, Sort Newest First, Sort Oldest First, and Shuffle Group, you should now find Move Group Up and Move Group Down. Try one. The whole show should move as a block above or below the next show, and focus should land back on that same heading. At the very top or bottom of the queue, it should do nothing.

With wired or wireless earbuds (or the lock screen controls), start an episode and use skip forward and skip back. They should jump forward and back inside the same episode, not switch to a different episode.

If you have an OPML subscription file in Files, open it and choose Earshot. It should import your shows instead of stalling.

### Chapter 28 — Build 126

*The app gets quieter and quicker under VoiceOver while something's playing. Kashe runs her whole day with audio on, so this is the one she feels everywhere at once.*

Here's the thing about how Kashe actually uses Earshot. There's always something playing. She's not stopping the show to check the inbox or shuffle the queue. The audio runs while she flicks around with VoiceOver, one-handed, between two clients.

And for a while that's exactly where the app dragged. Show going, and every flick came a half-beat late. The inbox especially. She'd open it mid-episode and VoiceOver would stutter, like it was waiting in line behind the playback. She figured that was the cost of doing two things at once, and learned to let it catch up.

This build keeps up. The inbox stopped quietly redoing the same work over and over while a show played, so flicking through it during playback is quick now, not syrupy. The episode, queue, and bookmark lists got the same once-over, a little less busywork on every move, so each flick lands when she expects it.

Then the scrubber, the seek bar in the player. It used to re-announce its own name every second while the time ticked, talking over itself. Now it says its name once and just updates the time in the value. She can sit on it and hear where she is without it interrupting itself.

Last one, while scrolling. Her Library is huge, we've been over that. Cover art used to get unpacked at full size right as she scrolled past, on the same thread doing the talking, so a fast flick down the list would hitch. Now the art comes in already sized for the row, off to the side, and the scroll stays smooth under her finger.

None of it is a new button. It's the app getting out of its own way while it works. For someone who never turns the audio off, that's most of the day.

**What to test:**

With VoiceOver on, start an episode playing. While it plays, flick through your Inbox. It should stay quick, not lag behind the audio. Same for the Queue, your episode lists, and bookmarks.

Open the full player and put focus on the seek bar. It should say "Playback position" once, then update the time in its value (like "12 minutes of 42 minutes"). It should not re-read its name every second. Swipe up or down still jumps 30 seconds.

Open your Library and scroll fast with VoiceOver while audio plays. The list should feel smooth as artwork comes in, no stalls. Lock screen and Control Center artwork should still look right.

### Chapter 29 — Build 127

*Kashe finally gets queue actions that say what they do, and the one she means by "next" actually plays next.*

She never loved the two names. To put an episode at the front of her queue, the rotor said "Add to queue, top." For the back, "Add to queue, bottom." Top and bottom. She knew which was which, but only because she'd drilled it in. Every time, a half-second of translating. Top means soon, bottom means later. Like reading a map to cross your own kitchen.

Now they say it plain. "Play next" and "Add to end of queue." The one she wants up front is the one that plays after whatever's on. The long show she saves for the drive home goes to the end, where she's been parking it for months. No translating.

And Play next got honest about the word next.

Here's where it used to bite her. She keeps her shows grouped, and she'd turned off Continue after group ends so one show doesn't bleed into the next while she's driving. Good. Except when a client mentioned something and she flicked over, found the episode, and hit Play next, it would land behind the playing show and then just stop. Her current show ended and the app went quiet, because the next one was a different show and she'd told it to stop at the edges. The thing she asked for got swallowed by a rule she set for something else.

Now Play next wins. If she says play this next, it plays next, group rule or not. The stop-at-the-edge setting still does its job everywhere else. It just stops arguing with her when she's pointing right at the thing.

She told a client's daughter about a show, Play-nexted her own note-to-self, and it came on right as the last one ended. No silence to fill.

**What to test:**

With VoiceOver, open the actions rotor on any episode. The two queue actions now read "Play next" and "Add to end of queue" instead of top and bottom. Play next puts the episode right after what's playing. Add to end of queue puts it last.

If you group your queue and have turned off Continue after group ends in Settings, Auto-advance: start a show, then Play next an episode from a different show. When the current one finishes, your Play-nexted episode should play, even across the group line. Normal auto-advance at a group edge should still stop the way you set it.

### Chapter 30 — Build 128

*Kashe stops opening menus to change a number. She flicks.*

Kashe stopped opening the speed menu. She just flicks now.

Speed is a thing she fidgets with. A dense interview show she takes at 1.5. A guy who already talks fast, she pulls back to 1.1 so she catches the asides. Changing it used to mean: find the speed, double tap, wait for the sheet, find the number in a grid, tap it, close the sheet. Five steps to nudge one notch.

Now she lands on the speed in the player and flicks. Up a touch, down a touch, and it says the new speed back to her as she goes. One and a half. One and a quarter. One. No sheet, no grid, no hunting.

The whole app works that way now. Anything that's a number you pick, you flick to change. Her sleep timer, the one she leans on at night when she drifts off mid-episode, is the same. Flick up for more time, down for less, all the way down to off. She doesn't feel around for a row of buttons in the dark anymore. She finds the timer and rolls it to where she wants.

It's the difference between operating a thing and just adjusting it. Like the volume knob in an old car. You don't look at a knob. Your hand knows.

She set a fast talker back to 1.1 on the drive out to her Tuesday client, heard "one point one times," and didn't think about it again.

What to test:

With VoiceOver, open the player and find Playback speed. Flick up to speed up, flick down to slow down. It should change right away and speak the new speed each time. To reach the full options (per-podcast, precise steps, reset), use the Actions rotor and choose "Open speed options."

Open the Player controls (the sliders button, top right) and find the Sleep timer. Flick up for a longer timer, flick down for shorter, and down again to Off. The same flick-to-change now works on the speed, skip, and limit settings throughout Settings and per-podcast settings too.

### Chapter 31 — Build 131

*Kashe finds a show she wants from the very beginning, and for once the app lets her hear it in order.*

**What to test:**

Open a podcast in your Library. At the top of its episode list there's a new All / Unheard filter. Unheard hides episodes you've finished; All shows everything. It defaults to Unheard and remembers your choice per show. With VoiceOver it announces the selection and the new count when you switch.

Select a podcast and tap Play oldest first. It should play that show's episodes from oldest to newest and keep going through the show, instead of jumping to a random inbox episode when one ends. It follows the All/Unheard filter you've set, and it leaves your existing queue alone.

She'd found a show worth starting from the beginning. Not the latest one. The first, then the next, in order, the way the people who made it meant it to go.

That used to be a fight. She'd open the show, find the oldest episode, play it, and the second it ended Earshot grabbed something else off the top of her inbox. A different show, a different voice. She'd back out, find her place, start the next one by hand. Three taps to move one episode forward. She gave up and listened newest first, which is a strange way to hear anything with a thread running through it.

This build put a Play oldest first right on the show. She tapped it once. It started at the beginning and stayed there, episode after episode, rolling forward instead of wandering off. Her queue, whatever she'd lined up for the drive, sat untouched underneath.

And the list kept itself clean while she worked through it. The filter up top, All or Unheard. On Unheard the ones she'd finished fell away, so the next morning the show was just what was left, not a wall she had to find her spot in. When she wanted one she'd already played, she flicked to All and there it was.

She set it going oldest first, left it on Unheard, and let the show tell itself to her in the right order for once.

### Chapter 32 — Build 132

*Kashe lands on a screen and hears where she is before what she can do to it, and the Queue tab finally tells her how much is waiting.*

**What to test:**

With VoiceOver, open each of the five tabs: Inbox, Queue, Library, Downloads, Settings. On each one the screen's title should read first, as a heading, before any toolbar or options buttons. Before this, you'd hear something like "Queue options" before the word Queue.

Check the Now Playing bar that sits above the tabs while something's loaded. It should read as one group labeled "Now Playing," not as loose, scattered controls.

Look at the Queue tab in the tab bar. With episodes queued it should show a count and a red badge, and VoiceOver should say "Queue, N items," the same way the Inbox tab already does. No stray extra number when you flick past it.

She runs the whole day off the bottom tabs, we've been over that, and lately mostly off the Queue (Chapter 21, Chapter 25). So she knows the exact shape of landing on a screen. Flick into a tab and the first thing the app would hand her, before the name of where she was, was the button to do something to it. "Queue options." She'd be acting on a place before she'd been told she'd arrived.

She'd stopped hearing it, the way she stops hearing most of these. You learn to wait one beat for the title and skip whatever comes ahead of it.

This build leads with the title. Inbox, Queue, Library, Downloads, Settings, each one says where she is first, as a heading, then the buttons. She lands and she knows she's landed. The Now Playing bar pulled itself together too, one tidy group with its name on it instead of a handful of stray controls she had to sort by feel.

And the Queue tab finally carries its number. The Inbox tab has told her how much was waiting for a while now (Chapter 22). The Queue never did, so she'd open it just to find out how deep the morning was. Now the count rides on the tab, said once, clean. She can tell from the bar whether it's two things or twelve before she goes in.

Small ones, both. But she touches that bar more than anything else she owns.

### Chapter 33 — Build 133

*Kashe's app finally opens where she told it to, the queue stops hoarding stale newscasts, and every row tells her how much time is left.*

**What to test:**

Set Settings, General, Default launch screen to Queue (or anything but Inbox). Force-quit Earshot and open it cold. It should open to the screen you picked, not always Inbox.

In Queue, Inbox, and Library, each episode row now shows time: "X min left" on one you've started, or the full length on one you haven't. Check the number matches where you are.

With VoiceOver, flick through episode rows. After the title, show, and time, you should hear a short one-sentence summary of the episode.

If you cap a show in its Inbox settings (say a news show kept to 1), its auto-queued episodes shouldn't pile up forever in the Queue. The oldest auto-queued ones drop off so only the newest stay. It won't remove the episode that's playing, or anything you sent with Play next.

She'd set it to open on the Queue ages ago (Chapter 9), back when one extra tap a day was worth fixing. Somewhere along the way it forgot. Cold launch kept dropping her on the Inbox, and she'd flick over to the Queue without thinking, the way you re-tuck a shirt. This build it lands where she told it. Queue, first thing, no detour.

Then the thing she hadn't caught. Her news show posts three times a day and she keeps just the latest in her inbox (Chapter 19). But the queue had been hoarding. Every newscast it auto-added stayed, a little stack of yesterday's and the day before's, stale by the time she reached them. Now the queue holds the same line: newest few, the old ones fall off on their own. It won't touch the one that's playing, and it leaves alone anything she sent with Play next (Chapter 29).

And the rows started telling her time. Not just a title now, but how long, and on the ones she's partway into, how much is left. "Twelve minutes left." She reads the queue before a stop and knows what fits in the driveway and what waits for the road. VoiceOver says it too, with a quick line on what each one's about, before she's opened a thing.

### Chapter 34 — Build 134

*Renata mentions a show again, and for once Kashe gets to look before she leaps, then drops one she never meant to follow without leaving her inbox.*

**What to test:**

In Search, find a podcast and Activate it (double-tap). It should open a preview with the show's description and recent episodes, not follow it on the spot. "Follow" is now a real toggle: follow it and the button reads "Unfollow." With VoiceOver, focus a result, use the rotor "Follow" action ("Now following X"), then it reads "Unfollow."

Swipe an Inbox row and choose "Unfollow this podcast." Confirm when asked. It removes the whole show and its episodes. VoiceOver users reach it as a rotor action.

In Search results, each result announces "result N of M," and a count is spoken when results settle. Touch the far-right edge of the list for the native iOS vertical scroll bar ("vertical scroll bar, adjustable") and flick up or down to jump about ten percent. If you use VoiceOver, please confirm that right-edge gesture on your device.

Queue rows now show "X min left" or full length, spoken and visible, matching the other lists.

Renata mentioned a show again. Easy, the way she does, like it costs nothing, knowing exactly where it lands on Kashe's pile.

This time Kashe searched it instead of following on faith. She found it in the results and double-tapped, braced for the old thing where a tap meant she'd already followed, one more name on the heap. Instead it opened. The description, the last few episodes, room to decide. She read a bit, heard what it was, and then chose. Follow. The button turned to Unfollow, plain, like it had been waiting for her to mean it.

The results read themselves out now too. Result four of nine, so she knew how far down she was instead of swiping into the dark.

And the other end of it, the pruning she's put off for years, got easier. A show she'd followed on a whim turned up in her inbox and she swiped the row. Unfollow this podcast. Gone, show and episodes both, no trip to a settings screen to find the door.

She didn't clean up the whole list. She never does. But she followed one on purpose and dropped one without a fight, same morning. For her that's new.

### Chapter 35 — Build 135

*The long show she saves has a stretch she's always skipped by feel; this build gives it chapters she can aim at, name, and tell the app to step over.*

**What to test:**

Play a chaptered show. The current chapter now shows under the title and updates as it plays. Use Previous chapter / Next chapter to jump between them; with VoiceOver they're rotor actions on the artwork, and each jump announces the chapter name.

Activate the chapter name to open the chapter list. Tap any chapter to play from there. With VoiceOver each chapter is one stop; double-tap to jump. Use the rotor action "Skip this chapter" to deselect one so playback skips it, "Include this chapter" to put it back. All chapters play by default; skip choices last the listening session.

In Search, results now count correctly: "result 1 of N, 2 of N, 3 of N." Duplicate listings of the same show are gone and the count is honest.

The long interview show she keeps oldest-first has a stretch in the middle of every episode she's never wanted. Housekeeping. Sponsor reads, a listener-mail bit, ten minutes before they get to the guest. For years she'd thumbed the skip button in the dark, guessing, overshooting, backing up, landing wrong twice before she gave up and sat through it.

This build gave the show its chapters. The player tells her which one's playing now, right under the title. She can step Previous and Next, and it says the name as she goes. The intro. The mail bit. The guest. She found the name, opened the list, and there the whole episode was, laid out in pieces she could aim at.

Better than that, she told it to skip the parts she skips. Flicked to the sponsor chapter, "Skip this chapter," and the next time around the show stepped over it on its own. Quiet where the ten minutes used to be. It forgets by morning, which is fine. She'll tell it again.

She jumped straight to the guest and let the rest keep itself.

### Chapter 36 — Build 136

*Last build gave her chapter controls but her own MP3 shows came up empty; this build reads the chapters embedded in those files so they finally appear.*

**What to test:**

Play a chaptered MP3 show, the kind made with tools like Auphonic (a long-running tech show is a good bet). The chapter list should now populate where it used to say "No chapters." It works while streaming, just hit Play, no need to download first.

Confirm the current chapter shows under the title and updates as it plays. Previous chapter / Next chapter jump and announce the name. Activate the chapter name to open the list, then tap a chapter to play from there. With VoiceOver, the rotor "Skip this chapter" steps over it on playback.

If you download the episode, the chapters should still show, read from the local file.

Last build handed Kashe chapters and she went straight to the show she'd wanted them on most. Her tech show, the one she's followed for years, the kind that runs long and wanders before it gets where it's going.

She opened the list and it said No chapters. Empty. The thing she'd just been given, missing on the one place she'd have reached for it.

She didn't say anything. Figured maybe that show just didn't do chapters, or the app only managed them on some and not others. Filed it under the usual: a thing that works in the demo and not in your hands. She'd had a build tease her before.

This build it's there. Same show, same Play, and the list came up full. The segments laid out and named, the way the people who make it must see them when they put it together. Streaming, no download first. She hit play and they were waiting.

The pieces had been inside the file the whole time. The app just hadn't been reading them. Now it does, even while it's pulling the show down over the air, and still does once it's saved to her phone.

She flicked to the part she always skips, told it to step over, and let the rest run.

### Chapter 37 — Build 137

*Kashe has been moving through chapters by the VoiceOver rotor; this build puts plain Previous and Next buttons right beside the chapter name, and lets her hide them if she'd rather not.*

**What to test:**

Play a show with chapters (one of the chaptered shows from the last couple of builds works). In the player, a chaptered show now shows a Previous chapter button to the LEFT of the chapter name and a Next chapter button to the RIGHT. Tap them to jump back or forward a chapter.

These buttons are on by default.

If you'd rather move through chapters with the VoiceOver rotor on the artwork, or just want a cleaner player, go to Settings, Playback, "Chapter navigation buttons" and turn it off to hide them.

Hiding the buttons never takes chapter navigation away. The artwork rotor Previous chapter / Next chapter actions still work whether the buttons show or not.

She'd been moving through her interview show by the rotor, flicking on the artwork to find Previous or Next chapter, then flicking again to fire it. It worked. It was a couple of steps, every time.

This build set two buttons right next to the chapter name. Previous on the left, Next on the right, a fixed spot she could land on and press, no digging through the rotor for the action first. She tried them a few mornings. Liked knowing exactly where they sat.

Then she went into Settings, Playback, and found the switch that hides them. Thought about it. Left it on. The rotor's still there under the artwork if she wants it, and now there's a button too. For once the app handed her both and let her keep whichever one her thumb went for.

### Chapter 38 — Build 139

*Kashe could read a show in the search preview but never hear it; this build lets her play an episode straight from there, streaming, and cleans up the descriptions that used to come through as raw HTML.*

**What to test:**

In Search, find a show and open its preview (double-tap a result). Tap any episode in there and it should start playing right away, streaming, with no need to Follow first. Nothing gets added to your library or queue, it just plays.

Open a show whose description used to come through as raw HTML, literal tags and code-looking text instead of words. The description should now read as clean, normal text. With VoiceOver, it should speak the readable text, never the tag soup.

She'd learned to look before she followed (Chapter 34). A name turns up, Renata mentions something, and she searches it, opens the preview, reads what it is before she commits to one more show on the pile.

But the preview only got her so far. She could read about a show. She couldn't hear it. To actually listen she had to follow first, then go dig it out of her library, then back it out if it wasn't for her. So mostly she'd guess from the description and follow on faith, which is how the pile got to be a pile.

This build she taps an episode right there in the preview and it plays. Streaming, nothing saved, nothing queued. Just the show in her ears so she can tell in two minutes what a paragraph never could. She played ten minutes of one, decided it wasn't for her, closed it. Nothing to undo.

And the description itself reads like a person wrote it now. One show she'd checked used to hand her a mess, literal tags and bracket-clutter where the words should be, and she'd read around it the way she reads around most things. This time it was plain sentences, start to finish. She didn't have to translate.

Look, then listen, then decide. For someone who's followed too much and pruned too little, that's the order she's wanted the whole time.

---

### Chapter 39 — Build 140

*Kashe streams on spotty roads and had given up on reordering her Quick Actions; this build makes streaming pick itself back up after a buffering dip, and lets her reorder those actions by VoiceOver instead of a drag.*

**What to test:**

On a weak connection, stream an episode (don't download it) and let a buffering dip happen without touching the phone. Playback should pick itself back up on its own, no manual play tap. If you pause it yourself, it should stay paused.

Go to Settings, Quick Actions. Focus a row, open the Actions rotor, and use Move to top, Move up, Move down, or Move to bottom to reorder them, for example putting "Play now" first. No dragging needed.

Not every drive is out past signal. Most are just spotty. A stretch of road where the bars drop to one and the show she's streaming hits a wall, goes quiet, and used to stay quiet until she found the phone and pressed play again.

Both hands are usually busy when it happens. A wheelchair half into the trunk. By the time she got to the phone the quiet had been sitting there a while, and she'd missed whatever she missed.

This build the quiet doesn't last. The show dips, waits out the bad patch, and comes back on its own. She caught it the second time and then stopped catching it, which is the point. The phone ran cooler through the rough stretch too, not the warm brick it used to be by the far end of the route.

Then the Quick Actions. She'd set them once and never touched them again, because touching them meant dragging a row to a new spot, and a drag you can't see is a drag you can't do. So "Play now" sat wherever it had landed, third or fourth down, and she reached past the rest to get to it.

This time the reorder lived in the rotor. Move to top. She put Play now first, so one flick does the thing she does most. No dragging, no guessing where the row went. She wondered why it took this long, then let that go too.

---

### Chapter 40 — Build 142

*(Canon note: these notes shipped on builds 142 and 143. Build 142 (1.0.0) stalled in Public beta review, so build 143 (0.1.0) re-shipped the same content.)*

*Kashe's show notes links finally work, her rows tell her what's downloaded versus streaming, transcripts open from the player, and the privacy screen gets shorter and truer as the version quietly turns 1.0.0.*

**What to test:**

Open an episode's show notes. Links should be tappable and open in your browser, and bold and italic should read as text, not tags. With VoiceOver, links announce as links. No images or trackers load.

On episode rows and in Now Playing, each episode says whether it's Downloaded, Downloading, or Streams when played. VoiceOver should speak that state.

When an episode has a transcript, open it from Now Playing. The text should read cleanly whether it came as VTT, SRT, JSON, HTML, or plain text.

In a show's episode list, open the sort menu and pick Alphabetical, Latest first, or Latest last. The order should change and VoiceOver should announce your choice.

Start a download, then close the app fully. Come back later. It should have kept going and finished on its own.

Privacy: onboarding and Settings now say plainly that Earshot collects no data, the old crash and analytics toggles are gone, and Settings shows version 1.0.0. Settings, Appearance also has theme, accent, and density, and Inbox and Downloads rows now say the show's name after the title.

A name comes up on the drive between clients, a resource somebody swears by, and it's sitting right there in the show notes as a link. It used to be dead text she'd read out and try to remember and never did. This build she taps it and it opens. No image clutter loading behind it, nothing following her out the door.

She's learned which stretches of her route go dark. So before one she checks the rows, and now the rows tell her: Downloaded, Downloading, Streams when played. No more guessing which show is actually on the phone. She queued three, saw two already down and one still coming, closed the app, drove. It finished while the app was shut. When she hit the dead patch the shows were just there.

One show she'd want to read back, not just hear. The transcript opens from the player now, plain text, hers to scroll.

On the way out she passed the version. 1.0.0. Earshot collects nothing, the screen says now, and for once the words match what the app was already doing. Renata had called it rough around the edges, back before any of this. Kashe didn't text anyone. She just noticed.

---

### Chapter 41 — Build 144

*The rotor Kashe reordered last build had been reading her list backwards; this build reads it her way, drops a doubled Mark as played, and makes Unfollow a Quick Action she can place herself.*

**What to test:**

Set your order in Settings, Quick Actions. Then flick down on any episode row with VoiceOver: the Actions rotor should offer your actions in that exact order, first one first. It used to read the list exactly backwards. If you'd reversed your settings to compensate, straighten them out; the order holds now.

Flick through a row's actions: "Mark as played" should be listed once, not twice.

Settings, Quick Actions has a ninth action: "Unfollow this podcast." Reorder it like the rest. Fire it from a row in Inbox, Downloads, or a show's episode list; it asks to confirm, then removes the show and its episodes. It doesn't appear on search preview episodes, and the sighted swipe still works with VoiceOver off.

Last build she moved Play now to the top (Chapter 39). What she never said was what happened next. She flicked down on an episode and Play now came up last. Dead last, after everything she reaches for least. She checked Settings. First, right where she'd put it. Back on the row: last. The list was coming out backwards.

She didn't report it. She reversed the whole list instead, upside down in Settings on purpose so the rotor would read it right side up. Two minutes. One flick fired Play now, same as promised. She just never said what it cost.

This build reads the list the way she wrote it, which meant her upside-down workaround came out backwards on the first flick. She went back to Settings and put the list in plain order for the first time. First is first. It held.

The stutter went with it. Mark as played had been showing up twice in the actions, the same words back to back, and she'd learned to flick past the echo like the doubled Remove from a while ago. Said once now.

And there's a ninth action to place: Unfollow this podcast. The pruning swipe is hers to position now. She put it at the bottom. A thing that removes a whole show should be a reach, not a reflex. It asks first. She's already used it twice.

---

### Chapter 42 — Build 145

*Kashe's downloads stop vanishing after updates, and her longest lists finally take a question instead of a scroll.*

**What to test:**

Pull down on Inbox, Queue, or Downloads to search that screen in place. VoiceOver announces how many episodes match when you submit. In the Queue, drag reorder pauses while a search is active; rotor moves still work.

Downloads survive app updates now, and this update repairs your existing ones. "Export audio file" works on episodes you haven't downloaded. With Wi-Fi-only downloads on, a cellular attempt says "Waiting for Wi-Fi" and starts by itself when Wi-Fi returns. A dead link can't fake-finish as an error page.

The garbled pitch-shifted blip before an export or download is gone, and the 4x scan is pitch-correct.

Unfollowing the show you're listening to stops playback cleanly, no crash.

The Actions rotor reads your order everywhere now: Now Playing artwork, Queue group headings, and the move actions in Folders and Quick Actions. Bookmark and folder rows say Delete and Share once each.

Rotor Delete in Library and Folders asks to confirm first.

Also: the Show notes row is easier to tap, Mark as played speaks and moves focus to the next row, and full-player artwork shrinks at big text sizes so the controls stay on screen.

She had a rule about update nights she'd never said out loud: re-download the drive shows after, not before. Updates had a way of eating the files. The rows still said Downloaded, but out past the last bar the truth came out, silence where a show should be. She never reported it. She just moved the chore to the other side of the update.

This build retires the rule. Downloads hold through an update, and this one goes back and heals the ones that had already gone hollow. She updated, re-downloaded nothing, and drove out past signal with the shows just there.

Then she found the search. Pull down on the Queue and ask. A client had mentioned an episode weeks back and it was in there somewhere, buried in a list she runs deep. Three letters and it surfaced, and VoiceOver said how many matched. She's spent years flicking through her own backlog like it was somebody else's filing. Now the list answers.

---

### Chapter 43 — Build 146

*Kashe's Sunday inbox pass used to mean one episode at a time; this build lets her check a batch and send it to the queue in one step.*

*Re-shipped unchanged as Build 147, which also bumps MARKETING_VERSION to 1.0.0 — the version now targeted for eventual App Store release, by build 200 at the latest. No functional or story changes between 146 and 147.*

**What to test:**

In the Inbox, tap Select in the toolbar. Every row switches to a checkbox, and VoiceOver says "selected" or "unselected" as you check each one, no extra announcement needed.

Check a few episodes. The Add to Queue button in the toolbar stays grayed out until at least one is checked, then announces how many you've picked.

Tap Add to Queue. Every checked episode queues in one move, in the same order they already sit in your Inbox.

Clear inbox is unchanged. It still works on its own, outside Select mode.

Sunday night is Kashe's planning night. She sits with coffee gone cold and works through the whole week's inbox, one episode at a time. Tap. Queue. Tap. Queue. Fifteen, twenty times some weeks, whatever piled up while she was too busy with clients to keep pace.

She never minded it exactly. It was just time spent, like folding laundry. You do it because it needs doing.

Tonight there's a Select button that wasn't there before. She taps it. The rows go quiet, and something new sits next to each one, a little box. She checks the first, the second, VoiceOver saying "selected" plain and fast, no fuss. She works down the list, picking the ones she wants for the week, skipping a couple she's not ready for.

At the bottom there's a button now too. Add to Queue. She leaves it alone at first, waiting to see if it does something odd. It tells her how many she's picked before she even taps it.

One tap. All of it lands in the queue, same order she checked it in.

She sits there a second, coffee still cold, wondering what she's supposed to do with the rest of her Sunday.

---

### Chapter 44 — Build 148

*Kashe finally starts pruning her subscription list with a VoiceOver rotor action instead of the swipe, and finds out why a notification she'd turned on never once fired.*

**What to test:**

In Library, use the VoiceOver rotor's Delete action on a show, then confirm Unfollow. It should complete cleanly, no crash. Same fix applies to deleting a folder in Folders.

Turn on "Notify on new episodes" for a podcast in its settings. If iOS notifications are actually off for Earshot, you'll now see a warning and an "Open Settings" button right there, instead of a toggle that looks on and does nothing.

She'd been saying she'd prune her subscription list for years. Sunday night, coffee cold again, she finally did it properly, rotor flick to Delete on a show she hadn't opened in months, double-tap, confirm Unfollow.

The app went dark. Not slow, not stuck. Gone. She sat with the blank screen a second, then reopened it. The show actually was gone, unfollowed clean. Everything else was fine. It just didn't feel fine, watching an app disappear on you mid-motion.

She didn't chase it. Filed it next to the other things she'd learned to work around: use the swipe instead of the rotor for that one action. Small tax, paid quietly.

Somewhere in the same stretch, she'd turned on notifications for a show she didn't want to miss the day of. Nothing ever came. She checked the toggle, still on. Checked it again a week later. Still on, still nothing. She figured the show just didn't push notifications, filed that one away too.

Both of those were true, and it turned out neither was actually broken the way she thought. The rotor delete works now, straight through, no blank screen. And that notification toggle finally admits when it's not really the app's decision. Denied permission shows as denied, with a door right there to fix it, instead of a toggle that just quietly does nothing forever.

She flicked to Delete on another show she'd been meaning to drop. It went, clean. Then she opened the one nagging notification setting and there it was, sitting plainly: notifications off at the phone level, a button to fix it. She tapped through, flipped it, came back.

She didn't message Renata about either one. But she noticed, the way she notices things she doesn't say out loud.

---

### Chapter 45 — Build 149

*Kashe's been fidgeting with playback speed since Chapter 30; this build fixes what sped-up audio actually sounds like, tightens per-podcast speed and auto-advance, and cleans up how playing from the Inbox handles the Queue.*

**What to test:**

Play any episode at 1.25x-2x. Voices should sound clean, not watery or metallic. Full 0.5x-5x range still works.

Change speed while playing a podcast for the first time. It should now apply to that show only, not every show, by default.

Switch between two podcasts with different speeds, locking your phone right as one auto-advances to the next. The new episode should start at its own correct speed immediately, not the previous show's.

With VoiceOver, flick the scrubber on a long episode. The step should scale with episode length, not always 30 seconds. The 4x fast-forward scan gesture should also just work, no hidden setting needed.

Play an episode straight from the Inbox. It should land in your Queue too, and stop counting as an untriaged inbox item while it plays.

Remove an episode from the Queue. It should not come back in your Inbox, and should not be marked played in your history.

Kashe keeps her long interview show at 1.3, not the 1.5 she's actually wanted since Chapter 30. Past 1.3 the host's voice goes thin, a wet, underwater wobble, like the tape itself got damp. She noticed it the first week and filed it under things that are just how a show sounds, the same drawer where she keeps a client's shaking hands or a floorboard that's always creaked. Not everything gets fixed. Some things you work around and stop mentioning, even to yourself.

She's got one earbud in at Renata's kitchen table, cuff wrapped around Renata's arm, waiting on the reading, half listening to the host ask his guest about a book neither of them will remember by Friday. Renata talks with her whole body even sitting still, and Kashe reads a blood pressure number off the rhythm of the machine before it even prints.

Numbers come back fine. She pulls the earbud, nudges the speed up past 1.3 out of habit, bracing the way she braces for that floorboard. Nothing gives. The host just sounds like himself, dry, clear, at a speed she'd quietly decided wasn't hers to have.

She could say something. Renata's right there, close enough to hand her the phone. Kashe doesn't. She packs up the cuff, says the numbers look good, and lets the interview run at 1.5 the rest of the route, finally sounding the way it should have all along.

---

### Chapter 46 — Build 150

*Kashe's been quietly re-enabling Voice Enhance every time she switches audio routes; this build makes it stick, and gives her a way to skip a show's intro automatically.*

**What to test:**

Turn on Voice Enhance for a podcast, start an episode, then switch audio routes mid-play (plug in headphones, connect Bluetooth, or switch to AirPlay). It should stay enhanced instead of quietly reverting to normal stereo.

In Podcast Settings > Playback, set "Skip intro" for a show (Off up to 1.5 minutes). Play a new episode of that show and confirm it skips ahead automatically. Resume an episode you'd already started and confirm it does NOT skip again.

After updating, confirm your subscriptions, inbox, queue, and resume points are all still there.

Kashe had Voice Enhance on for the small weekly show, the one she keeps quiet about. In the driveway it sounded fine. The second she pulled out and the car grabbed the phone over Bluetooth, the host went thin and flat, like someone had reached in and turned a dial back to default. She figured that was just how it sounded through the car speakers and let it go.

It kept happening. Earbuds to Bluetooth, Bluetooth to the windowsill speaker at night. Every switch, the same reset. She never mentioned it to Renata. She just turned Voice Enhance back on each time, one more tap in a day already full of them.

This build holds it through the switch. Plug in, connect, cast to the speaker, and it stays exactly how she left it.

That same show still opens with twenty seconds of the same jingle every week, and she still thumbs past it by feel before the talking starts. Podcast Settings has a dial for that now too. She sets it once. The jingle just isn't there anymore, and neither is the reach for the skip button.

---

### Chapter 47 — Build 151

*A full week with no new build passes, the longest quiet stretch in a while, while the app is quietly rebuilt underneath for thread safety; two old bugs get caught in the act, and Earshot Plus opens so the app can be supported.*

**What to test:**

Lock your phone mid-episode with cover art on the Lock Screen, several times across a few shows. Playback should keep going, no drop-out.

Refresh a show that lists episodes with odd or missing dates. They should land in the right order every time, not occasionally scrambled.

Open Settings and find Earshot Plus. You can now support the app: unlock unlimited follows, or leave a tip. Confirm the purchase flow and restore both work.

After updating, confirm your subscriptions, inbox, queue, and resume points are all still there.

A week went by and nothing changed. No new build, no little box appearing next to something, no toggle behaving differently than the day before. After months of small surprises, the quiet felt almost loud.

She didn't know the whole thing had been taken apart and rebuilt underneath, every moving piece now made to answer to one strict foreman who won't let two of them grab the same wire at once. She'd have no word for it. She just knew the app stopped doing two small things it used to do.

Locking her phone mid-episode with the artwork up used to, once in a while, drop the whole thing. Rare enough she never caught it happening, just noticed the silence and reached to restart. That stopped.

The other she'd never have named. Now and then a show's episodes came in scrambled, last week's stacked on this week's, and she'd sort it in her head without thinking. A crack older than her whole time with the app, finally sealed.

And one thing was new, the only new thing all week: a quiet line down in the settings, a way to actually pay for it. Renata's nephew built this, and she'd been running on his work free for most of a year, which sat wrong with a woman who has never let a debt go unpaid.

She didn't tell Renata. She found the button and settled it.

---

### Chapter 48 — Build 152

*Four things she'd quietly given up on start working again in one morning: the reasons to go Plus show up, the queue lets her drag shows into order, sped-up voices stop sounding metallic, and turning on auto-queue finally grabs the newest episode right then.*

**What to test:**

Open Earshot Plus from Settings. The list of what you get should be visible again, not blank.

In the Queue, tap Edit and drag an episode to reorder it by hand. It should move and stay put.

Speed a show up past 1.3 and listen. Voices should sound clean, not metallic. Does sped-up audio sound right to you now?

Turn on auto-queue for a show you actively follow. Its newest episode should drop into your Queue right away, not wait for the next one to publish. Did the newest episode appear?

After updating, confirm your subscriptions, inbox, queue, and resume points are all still there.

She found the metallic thing first, the morning after she paid. Sped a show past 1.3 the way she does on the route, and the host came back with a wire in his throat, every S a little serrated. She sat with it a day, decided her ears were just tired, and stopped speeding shows up. A thing she'd earned back in the spring, handed back without a word.

The Plus screen had gone quiet too. The list of what her money actually bought had stopped showing, a blank where the reasons used to be. She'd already paid, so it cost her nothing but the small worry that she'd bought a blank.

The queue was the one that made her mutter. She could add and drop episodes, but not take two shows and swap them by hand, and some mornings the order matters more than the list.

And auto-queue, when she finally trusted it on the show she never misses, sat there empty, waiting on next week instead of handing her this week.

This build gives all four back at once. Voices come clean at speed again. The Plus screen says what it's for. She drags Tuesday's show above Monday's with one finger. And the second she flips auto-queue on, the newest episode is just there, waiting.

She didn't report any of it. She just noticed, four times in one morning, that something she'd stopped expecting to work was working again.

---

### Chapter 49 — Build 153

*The release candidate. Kashe's single-button earbuds finally pause on the first press, and this is the last quiet build before Earshot reaches the App Store. (This chapter is the story portion only; it ships below a divider, after the build's factual notes.)*

Kashe pinches the left earbud to pause, the way she does forty times a day. A client's asking her something. The host keeps talking.

She pinches it again. Nothing. She knows this move cold: one press, quiet, both hands free for the cuff. Except lately the press went nowhere, and she'd end up digging the phone out of her pocket to stop the audio the long way. She'd started pressing twice on reflex, then reaching for the phone before the second one landed. Filed it under things her earbuds just don't do. Not the app.

It was the app. The button had been talking the whole time. Earshot just wasn't listening for that one word, one press meaning stop, going by its own stale idea of whether it was already stopped. Now it hears it the first time.

She pinches once between clients. The host stops mid-sentence. She pinches again and he picks up right where he dropped off. One press, every time, the way she'd always assumed it already worked.

She doesn't know this is the last of the quiet builds. That after this one it stops being just her and Renata's nephew and a handful of testers, and turns into a thing anyone can go and find. She just gets in the car, presses the button, and the show comes on.

---

### Chapter 50 — Build 154

*The app kept crashing about ninety seconds into any episode on her large library; this build makes playback stay up, and quietly cleans up the Now Playing bar for VoiceOver.*

**What to test:**

Play an episode and let it run past a minute and a half without touching anything. It should keep going, no crash, even with a large library.

Let an episode finish on its own with nothing queued behind it. The Now Playing bar should disappear, and VoiceOver should say "Episode finished."

Pause an episode. The bar should stay put so you can start it again.

With VoiceOver on, flick through a screen. The Now Playing group should read last, just above the tabs, not first.

After updating, confirm your subscriptions, inbox, queue, and resume points are all still there.

The show would get about a minute and a half in and just die. Not pause, not stumble. Gone, screen and all, like someone reached over and shut it off. She follows more shows than she'll admit to, and that turned out to be the reason, though she'd never have connected the two.

The last two builds handed her back small things that worked, and she couldn't use any of them past ninety seconds. She'd started timing it without meaning to. Pull out of a client's drive, get a sentence into the host, brace for the drop.

This build lets her forget she was counting. She pulls out, the host starts, and a minute and a half comes and goes with nothing under it but the road.

The other thing she only caught with the phone in her pocket and the earbuds in. When a show ends on its own now, a small voice says episode finished, and the dead little bar that used to sit there afterward is just gone. Pause instead and the bar waits, the way it should. She'd never have asked for either one. She just stopped reaching to check whether it was really over.

---

### Chapter 51 — Build 155

*On her large library, long listening sessions used to warm the phone up; this build stops that background busywork so it stays cool over an hour or more, while still saving her place just as safely.*

**What to test:**

On a large library, play an episode at a faster speed like 1.5x and let it run for an hour or more. The phone should stay cool, not warm up in your hand or pocket.

While it's playing, force-quit the app and reopen it. It should drop you back within a few seconds of where you left off.

After updating, confirm your subscriptions, inbox, queue, and resume points are all still there.

She'd been blaming the sun.

The phone rode warm in her breast pocket most afternoons, and she'd decided it was the dashboard, the July light, the long drives with a show running between the far clients. She'd catch it at a stoplight, press two fingers flat to the back of the case the way she'd feel a forehead, and think: hot again. Not a word to anyone. You don't report the weather.

It wasn't the weather. The app had been doing quiet busywork the whole time she listened, over and over, every few seconds, a full hour of it stacked under one episode. On a following as big as hers it added up to a phone running a low fever all afternoon.

This build lets it rest. She plays a long interview at one and a half speed across three visits, and the phone comes out of her pocket at the end no warmer than it went in. She presses two fingers to it out of habit before she can stop herself. Cool.

She kills the app at a light, the way she does when her hands need something to do, and opens it again. It sets her down a breath from where she left off, like it never went anywhere.

She'll tell Renata the heat's gone. Or she won't. Either way she's stopped checking it like a patient.

---

### Chapter 52 — Build 157

*Anything she queues now downloads itself for offline, so the dead-signal drive no longer needs a second pass the night before, and the downloads that piled up for months clear in one tap.*

**What to test:**

Add episodes to your queue, by hand or by letting them auto-queue. With auto-download on (Settings > Downloads, on by default), each queued episode should download for offline on its own, honoring your Wi-Fi-only setting.

Turn on "Delete downloads after played" (Settings > Downloads, off by default). Mark a downloaded episode played and its download should disappear on its own.

On the Downloads screen, tap the trash button in the toolbar (also under Settings > Downloads) to clear every download at once. Confirm the count, that it asks first, and that any in-progress downloads cancel too.

Play a long episode above 1x for a while. Playback stays smooth, place still saved, phone still cool.

Sunday night, coffee going cold, she built the week's queue the way she always does. Work through the inbox, send what she wants to the queue, let the rest wait.

Then the second chore, every Sunday. Go back through and download each one for the Thursday client, the one out past the grain elevator where the signal quits for good. Thumb down the list, confirm each Downloaded label one at a time, because a show that says it's there and isn't is worse than silence on that road.

This week she forgot the second part. Caught herself Thursday morning already onto the gravel, bracing for the gap. But the shows played. Every one she'd queued Sunday was sitting on the phone, downloaded while she wasn't looking.

She never asked for that. It just did the chore she'd done by hand for years.

The other thing she found by accident. Her downloads had quietly eaten the phone, months of finished episodes she'd never cleared. Back in spring she'd deleted a hundred photos to make room and blamed the camera. She turned on delete-after-played, cleared the rest in one tap, and watched the number fall to almost nothing.

She didn't tell Renata. She just had her phone back.

---

### Chapter 53 — Build 160

*She'd had a few flat folders for a while; this build lets her nest them, file shows and episodes into them from anywhere, and move a whole batch in one go.*

**What to test:**

Make a folder, then make a folder inside it, as deep as you like. Navigate in and VoiceOver reads the breadcrumb of where you are; "Go up one level" steps back out.

Open a podcast's own settings and assign it to one or more folders from there.

On any row, in the Inbox, a show's episodes, Downloads, or the Library, open the VoiceOver actions rotor and pick "Add to folder" or "Move to folder."

Select several podcasts, or several episodes, and file the whole group into a folder in one move. Earshot speaks the count and the result.

Open a folder's Episodes section and confirm hand-picked single episodes live there too.

She'd had folders for a while, but they were piles. A few of them, flat, named once and never opened again, shows dropped in and forgotten like a drawer you quit reaching into.

This week they turned into something she could keep. She made one for her Thursday route, then one inside it, then one more, and Earshot read her the trail as she went, where she was and a step back up when she'd gone too deep.

Then the part she didn't expect to like. Sunday night, coffee going cold, she checked off a stack of shows in the inbox and filed the whole batch into a folder in one move. It told her how many, and that it was done. No thumbing them in one at a time.

It reminded her of her trunk. Everything in its bin, the cuff here, the straps there, the chair folded where it folds, all of it found by feel in the dark because she'd put it where it went. She'd never say that out loud. But she caught herself packing her shows the way she packs the car, and something about that sat right.

---

### Chapter 54 — Build 161

*Her folders stop being places she puts shows and become places she can listen from, carrying the same trail through Inbox, Queue, Downloads, Now Playing, and Stats.*

**What to test:**

With VoiceOver on, expand and collapse nested folders from the Actions rotor. The visual expand control should not add another flick stop, and focus should stay on the folder.

Choose a folder in Inbox, Downloads, and Listening Stats. Each view should include its subfolders, announce the new result once, and let you return to All folders from an empty result.

Group the Queue by folder and try the group actions. Start playback from a folder, confirm Now Playing says "Playing from" that folder and opens it, then start something from Inbox and confirm the folder context clears.

Sunday night used to be a list of lists. Inbox first. Queue next. Downloads after that. She knew which shows belonged to Thursday, but the app didn't. She carried the grouping in her head and rebuilt it on every screen.

Now she picks Thursday Route in the Inbox and the rest falls quiet. The Queue gathers those episodes under one heading. Downloads shows what will still play past the grain elevator. When she starts the first one, the player tells her where it came from and can take her straight back there.

She expands the folder once, then collapses it. VoiceOver stays where she left it. No stray button to step around. The small weekly show is tucked under the route beside the long interview, exactly where she put both of them.

At the end of the week she opens Stats and chooses the same folder. The number isn't impressive and doesn't need to be. It is simply the time between one client's driveway and the next, gathered without her keeping count.

She used to think a folder was where something waited. This one moves with her.

---

### Chapter 55 — Build 171

*The long way home*

Since build 161, Earshot has rebuilt library upgrades, local-data deletion, OPML import, and Bluetooth playback.

**What changed**

Earshot upgrades App Store and TestFlight databases through a tested path. Work happens off-screen so VoiceOver remains responsive. It checks storage, makes recoverable backups, repairs duplicate identities safely, preserves downloads, and avoids repeating completed work. The preparation screen says “Upgrading your library database” and cannot wait forever for a missing announcement callback.

Delete all local data is recoverable. Device tests found a feed refresh writing during deletion and the launch path reopening files mid-reset. Both are blocked and awaited. The final test stayed alive and showed onboarding in-app.

Large OPML imports fetch a small number of feeds concurrently, save in small batches, yield during insertion, and move the count as feeds finish. The first import keeps the newest 10 episodes per podcast. Older history can arrive later without flooding the Inbox or download path.

Newly followed podcasts now default Download episodes to none. Auto-download queued episodes stays on, so episodes deliberately queued still download. This reduces surprise storage, network use, processing, and heat after a large import.

Bluetooth now reports both the current transport rate and selected speed. When paused above 1x, accessories can see “paused, preferred speed 1.5x,” allowing one-button controls to pause correctly. This adds no timer, polling, or extra update cycle.

**What to test**

Update without deleting Earshot. Let all three preparation steps finish. VoiceOver should keep speaking and Earshot should open without a force-quit. Confirm subscriptions, folders, queue, positions, bookmarks, history, settings, and downloads remain.

Import a larger OPML file. The count should move and VoiceOver should remain usable. New podcasts should initially contain no more than 10 episodes. Confirm Download episodes defaults to none, then queue one episode and confirm it still downloads when Auto-download queued episodes is on.

Play above 1x using Bluetooth headphones or glasses. One press should pause and another resume. Try Shokz, Bose, Meta Ray-Bans, or another accessory. Skip commands should still work.

Kashe had put off the update until Sunday night.

She had the week arranged: Thursday Route nested under Work, a queue long enough to get past the grain elevator and back. Updating the library felt like opening every kitchen drawer before company arrived.

She did it with coffee cooling beside her. VoiceOver counted the steps. The second said it was upgrading the library database, which was at least honest. She waited for the silence that makes an app feel broken.

It kept talking. Then it opened.

Thursday Route was there. So was the queue. The long interview knew where she'd stopped. The downloaded episode still played in airplane mode. She checked more than needed, because trust and habit are different things.

Renata sent an OPML file with sixty shows. Kashe imported it, expecting another frozen screen. But the count moved. Not evenly, because some feed servers answer mail by horse, but it moved. VoiceOver stayed with her. The phone stayed cool.

The shows did not volunteer their entire family histories. Ten episodes each was enough. They did not start downloading a small nation's worth of audio either. She queued one for Thursday and that one downloaded.

The next morning a client asked a question while a show played at one and a half speed through her glasses. Kashe pressed the button at her temple. Silence, first try. She answered, pressed again, and the host returned without drama.

Databases moved, repaired, and reopened. Imports learned how to breathe. Yet the part she felt was smaller. The phone stayed in her pocket. The button worked. Her things were where she'd left them.

She sent Renata one message.

“Tell him the drawers are all still closed.”

---

### Chapter 56 — Build 172

*Keeping time*

Build 172 reduces unnecessary background work during accelerated playback.

**What changed**

Playback housekeeping now follows real time instead of podcast time. At 2x,
Earshot had been updating its position, checking chapters, recording listening
progress, and considering lock-screen corrections about twice as often as it did
at 1x. Those small jobs continued for the entire episode.

The main playback update now runs about once per real second at every speed.
Steady lock-screen elapsed-time corrections occur every fifteen seconds. Play,
pause, seek, speed changes, episode changes, and Bluetooth commands still update
immediately. Earshot keeps the same voice-quality processing.

**What to test**

Play a downloaded episode at 1x, 1.5x, and 2x for several minutes at each speed.
Compare how warm the phone feels. Try with the screen open and locked.

Confirm the playback position advances normally. Pause and resume from Earshot,
the Lock Screen, and a Bluetooth accessory. Seek forward and backward, change
speed, and confirm the Lock Screen remains accurate.

Kashe noticed heat the way she noticed most things: after working around it for
long enough that the workaround had become routine.

At one and a half speed, the phone went in the outside pocket of her bag instead
of the pocket against her leg. At twice speed, it sometimes stayed on the car
seat. She had never described this as a bug. It was simply where the phone went.

Renata asked her to try another build. Kashe played the same downloaded episode,
locked the screen, and drove the familiar road beyond the grain elevator. The
host spoke quickly. The phone kept her place. The button on her glasses paused
when she reached the client's driveway.

When she picked up the phone, it felt like a phone that had been playing audio,
not a hand warmer with a podcast attached.

She put it back in her pocket.

That was the whole review.

---

### Chapter 57 — Build 187

*Everything where she left it*

**What changed**

This build is the 1.1 release candidate. It upgrades an existing Earshot library without asking you to delete and start over. The tested upgrade preserved 100 podcasts, 27,755 episodes, the queue and its order, playback positions, played state, settings, listening history, and downloaded audio.

Library now has a “Refresh library” button on both iPhone and Mac. VoiceOver says when refresh starts and when it finishes. Pull to refresh still works on iPhone.

**What to test**

Install this build over the Earshot version you already use. Do not delete the app first. Let all three upgrade steps finish, then confirm your podcasts, Inbox count, queue order, saved positions, played episodes, settings, history, and downloads are still there.

Open Library and find “Refresh library.” Activate it. VoiceOver should say “Refreshing library,” remain responsive while feeds update, then say “Library refreshed.” Activating it again while refresh is running should not start a second refresh.

Kashe waited until after the last client.

Not because the update looked dangerous. Updates rarely look dangerous. They sit there under a button with two calm sentences and leave the danger to your imagination.

Her Thursday queue was already built. The long interview was paused a little past six minutes. The small weekly show was downloaded for the road beyond the grain elevator. She knew all three facts without checking, which meant she cared whether the app did too.

She installed the build.

VoiceOver counted three steps. Kashe stood at the kitchen counter with one hand on the phone and the other still holding her keys. When Earshot opened, the Inbox had its count. The queue had its order. The interview knew the second where she'd stopped.

She checked the download anyway.

Downloaded.

“Fine,” she said, to nobody.

The next morning one of her news shows was late. Usually she'd wait and blame the feed. You don't report the weather. But Library had a button now: Refresh library.

She pressed it. Earshot said it was refreshing. A moment later, it said it was done. The new episode was there.

No empty shelves. No rebuilding Sunday night's work. No wondering whether the app had heard her.

At the first red light, she sent Renata a message.

“Tell him the drawers stayed shut. He added a handle.”

---

Chapter 58, Build 189

Every shelf, every time

Library refresh works again, and its answers distinguish complete, partial, and failed work. Kashe had stopped trusting a button that said it was done while yesterday's shows stayed on the shelf. She tried the new build, watched the missing interview arrive, then turned off the network. This time Earshot said the refresh failed. Short, plain, and true.

“Keep that answer,” she told Renata. “The honest one.”

Chapter 59, Build 191

The long list

Kashe found the old list in a folder named Moving Day. It held years of listening: news from three cities, interviews Renata sent her, a language show she kept promising to restart, and the quiet history program she saved for long drives.

The first time she imported it, the phone grew slow beneath her fingers. With the next build, the list was just as long, but the phone stayed with her. She moved through the screens while Earshot kept sorting and VoiceOver kept answering.

Renata asked whether the import was faster.

“Yes,” Kashe said. “But better than that, I did not have to leave.”

Chapter 60, Build 192

The other pocket

What changed

Earshot now shows whether iCloud is syncing and when it last completed. Queue, folders, playback position, and listening history reconcile across devices without claiming success early. Persistent failures are announced once instead of repeatedly interrupting VoiceOver.

New Inbox episodes appear after the first durable refresh batch instead of waiting for a large library to finish. A podcast can also load older episodes 10 at a time.

Profiling found that build 191 could keep refreshing hundreds of feeds after lock. This build stops foreground-owned refresh work at lock, preserves real iOS background tasks, and later resumes with feeds that have waited longest.

What to test

In iCloud settings, confirm active and last-completed status. Make a queue or folder change on one device and confirm it reaches another. Try an offline change, reconnect, and confirm it propagates.

Play at 1x, lock the phone, and leave it in your pocket for 30 minutes. It should settle instead of staying warm. Confirm audio and VoiceOver controls keep working.

Open a large podcast and load older episodes. Each activation should add the next 10 without flooding Inbox.

Kashe changed the queue in the kitchen.

The phone was by the coffee maker. Her other device was zipped in her work bag beside the blood pressure cuff. She moved the long interview below the morning news and left without checking twice.

At the first driveway, she opened the bag. The queue had changed there too.

Plenty of apps promise that one screen will know what happened on another. Kashe treated those promises like weather forecasts for next month.

Earshot told her when iCloud had last finished. Not a spinner left forever. A time she could hold it to.

On the long drive, she played the language show and locked the phone. It stayed in her pocket past the grain elevator without checking the whole library.

At the client’s house, she touched the back of the phone out of habit.

Cool.

That evening she opened an older show and asked for 10 more episodes. They arrived without burying the Inbox.

Renata called while Kashe was moving the interview again, this time on the device from her bag.

“Does the other one know?” Renata asked.

Kashe listened to the sync status finish.

“It knows,” she said. “And now it tells me when.”

---

### Chapter 62 — Build 200

*Both copies*

**What changed**

This is the first Earshot 1.1 production iCloud release candidate. Earshot privately syncs followed podcasts, folders, queue order, playback position, played state, bookmarks, listening history, and shared settings. Episode catalogs and downloaded audio stay on each device.

The iCloud screen reports when work is active and when this device last completed an operation. Routine syncing stays quiet. Persistent failures are announced once.

Remote unfollow is safer. If another device removes the podcast that is currently playing, playback stops, the full Now Playing screen closes, and Earshot remains open.

Known limitation: removing an individual episode from Inbox does not sync in 1.1. Each device builds Inbox from its own local episode catalog.

**What to test**

Install over your existing Earshot copy. Do not delete the app first. Confirm your library, queue, positions, history, settings, and downloads survive.

Make queue, folder, playback-position, and bookmark changes on each device. Try one change offline, close and reopen Earshot, reconnect, and confirm it reaches the other device. Downloads and Earshot Plus access must remain local to the correct device/account.

With VoiceOver, check Settings, iCloud Sync. Routine work should not interrupt or move focus. Report any missing data, crash, unusual warmth, repeated announcement, or control that becomes hard to reach.

Kashe moved the interview on the phone before she left the kitchen.

At the first driveway, she opened the other copy. The interview was where she'd put it. She listened for a minute, paused, and put that device away.

Back in the car, the phone knew the new place.

For weeks she'd treated this like a trick that might stop working if she looked at it too closely. One pocket knew something. The other pocket learned it. She still checked.

That evening she turned off the network, moved the news show, and closed Earshot. Renata would have called this trying to break it. Kashe called it Tuesday.

She reopened the app before reconnecting. The queue was still there. When the network returned, the other copy caught up.

Kashe checked the downloaded show for the gravel road. Still downloaded, only here, exactly where she'd left it.

“Both copies?” Renata asked later.

“Both copies,” Kashe said. “Not the same copy.”

---

### Chapter 63 — Build 202

*Where her finger says it is*

**What changed**

The mini player now stays in its own place above the tab bar on iOS 26. With
VoiceOver, you can find the title and playback controls by exploring that part
of the screen with one finger, as well as by swiping.

Podcast episode sorting is now one reversible control: “Sort oldest to newest”
or “Sort newest to oldest.” It never starts playback or changes the queue.

This build uses Earshot's production private-iCloud schema. Followed podcasts,
folders, queue state, playback position, bookmarks, listening history, and
shared settings can synchronize between devices. Downloads and purchase access
stay on the device where they belong.

**What to test**

With VoiceOver on, start an episode and move one finger upward from the tab bar.
Confirm you can find the mini player and each visible control where it appears.

Open a podcast and activate the chronological sort control twice. Confirm the
episode order reverses each time, the button name changes, and no audio starts.

On two devices using the same iCloud account, change the queue, a folder, a
bookmark, or playback position and confirm it arrives. Try one change offline,
reopen Earshot, reconnect, and report how long it takes. Report missing data,
repeated announcements, unusual warmth, or unexpected focus movement.

Kashe found the player the old way because the old way worked.

She put VoiceOver on Library and flicked back once. Now Playing. She had done it
often enough that the motion belonged to her hand, not her attention.

Then Renata asked her to touch where the player was.

Kashe slid one finger upward from Library. The episode title met her there. A
little farther across: skip back, pause, skip forward. The controls occupied the
same place under her finger that they occupied on the screen.

“That is better,” she said. Not because swiping was difficult. Because a thing
should be where it says it is.

In the podcast list she found another old workaround removed. The button no
longer promised an order and then began talking. It offered oldest to newest.
She pressed it. The list reversed and stayed quiet. The same button now offered
newest to oldest.

On the other device, the queue change from the kitchen arrived. The download
for the gravel road did not. Both copies, still. Each thing in its proper place.

Kashe put the phone in her pocket without checking a second time.

---

### Chapter 64 — Build 205

*The door opens twice*

**What changed**

The build 203 candidate fixed the upgrade crash, but device testing found that
opening Earshot again could still take about 30 seconds and leave VoiceOver
barely responsive. That candidate was retired before TestFlight distribution.

Build 205 fixes the repeated-launch delay. iCloud reconciliation now reads the
small identity records it needs once instead of reopening a huge episode
library hundreds of times. Launch progress also no longer holds the Library
behind VoiceOver announcements. No VoiceOver wording or folder behavior has
changed.

The tested App Store upgrade preserved the imported library. Cold launches and
returns from the background completed in about one to one and a half seconds.

**What to test**

Install this build over the App Store version without deleting Earshot. Large
OPML libraries are especially useful. Complete the database upgrade, confirm
Library appears, then close and reopen Earshot several times. Return from the
background too. Each launch should stay under five seconds.

With VoiceOver, move through Library and Folders while iCloud synchronizes.
Check Settings, iCloud Sync; temporary Syncing is expected, but it must settle
to Available. Report any missing subscription, crash, stuck Syncing state, or
VoiceOver delay.

Kashe opened the long shelf again.

The first fix had carried every box through the upgrade without dropping one.
Then she came back later and waited at the same door while VoiceOver struggled
to answer. That copy never went any farther.

This time the Library opened before Renata finished asking whether it had.
The interview still knew where she'd stopped. The Thursday folder was where
she'd left it.

Kashe closed Earshot and opened it again.

“Still there?” Renata asked.

Kashe moved through the folders. VoiceOver stayed with her while iCloud finished.
Then she closed it and opened it a third time.

“A door does not only have to open once,” she said.

---

### Chapter 65 — Build 206

*The broken thread*

**What changed**

Build 205 received two TestFlight crash reports from the same tester. One came
while VoiceOver was reading continuously; another came after Earshot moved to
the background. VoiceOver did not cause either crash. Both reports exposed the
same broken listening-history relationship during private iCloud
reconciliation.

Build 206 repairs invalid older history links before SwiftData can open them.
If the podcast still exists, Earshot preserves the listening record and removes
only a missing episode link. If no podcast identity survives, it removes only
that unusable history row. Cloud reconciliation now resolves history identity
away from the partially loaded models that could trigger the crash. No
VoiceOver wording or focus behavior changed.

**What to test**

Install this build over build 205 without deleting Earshot. Open it, move it to
the background, and return several times. Play and pause an episode long enough
to create listening history, then repeat those launch checks. With VoiceOver,
use a two-finger swipe down to Read All in Library, Inbox, and Settings, iCloud
Sync while synchronization is active. If convenient, unfollow a disposable
show, let iCloud settle, and reopen Earshot. Confirm the Library, playback
position, listening statistics, and iCloud status remain usable.

If Earshot crashes, always submit the crash through TestFlight and include the
approximate time and action. Submit every occurrence, even after reporting one:
the crash log—not a screenshot or comment alone—is what lets us identify the
signature and prove whether the repair held.

Kashe found two torn threads in the ledger.

Renata had been reading the shelf aloud when the first one snapped. The second
waited until the ledger was carried into the next room. Neither the voice nor
the doorway had cut it; both had merely pulled on the same old break.

Kashe repaired the thread before opening the ledger. Where the title still had
a home, she kept the hours and tied them back to it. Where only an episode name
had vanished, she kept the listening time. Only the line with no surviving
home was set aside.

Then she opened the ledger, let Renata read from the first shelf to the last,
closed the door, and opened it again.

This time the thread held. If it ever broke again, Kashe asked for the torn
piece itself—not only a description of the sound it made.

---

### Chapter 66 — Build 209

*The place between two voices*

**What changed**

Build 209 makes playback handoff deliberate. When you resume the same episode
on another device, Earshot asks your private iCloud database for the newest
position and playback rate before audio starts. The request has a short bound:
offline or unavailable iCloud never prevents local playback, and a pending
pause, seek, rewind, or rate change retries after the connection returns.

The automatic download-cleanup setting is now called **Delete downloads when
done**. It remains off by default. When enabled, one rule removes a downloaded
episode after you finish it, mark it played, remove it from the queue, or clear
the queue. Removing an episode still does not mark it played or inflate
listening statistics. Automatic queue limits remain non-destructive.

This candidate also contains build 206's repair for the private-iCloud
listening-history crash. Builds 207 and 208 were direct device-verification
builds; 209 is the next TestFlight candidate.

**What to test**

On two devices signed into the same iCloud account, play an episode on device A,
change its playback rate, pause, and resume that episode on device B. Confirm
both the position and rate arrive. Repeat from B to A, including one rewind and
one skip forward. Then make a change offline, close Earshot, reconnect, and
confirm the later device resumes from the offline change. Local playback should
still begin promptly whenever iCloud is unavailable.

In Settings, Downloads, turn on Delete downloads when done. Download a queued
episode, choose Remove from queue, and confirm it also leaves Downloads without
being marked played. Repeat with the setting off and confirm the download stays.
If convenient, test Clear queue with the setting on.

Open, background, and return to Earshot several times while iCloud is active.
If Earshot closes unexpectedly, submit every crash through TestFlight and tell
us the approximate time, device, episode, and action. Repeated crash logs are
essential: the log itself is how we distinguish a new failure from the
listening-history crash already repaired.

Kashe paused the interview on her phone before opening the Mac.

For years, the dangerous part had been the quiet between devices. One copy knew
the sentence; the other only knew the beginning. This time Earshot checked the
small note in iCloud before the second voice spoke. Four minutes and six
seconds. One and a half speed. The same breath, continued in another room.

Later she abandoned a downloaded panel discussion. She removed it from the
queue and found the file gone too—not because Earshot had called it finished,
but because she had said she was done. Her listening ledger remained honest.

Renata asked what had changed.

“The space between them,” Kashe said. “It finally remembers.”

---

### Chapter 67 — Build 210

*The episode was still there*

**What changed**

Build 210 fixes a crash caused by an episode being removed through private
iCloud while Earshot still held an older copy of it. The crash could appear
while browsing an episode's VoiceOver Actions rotor, when Earshot moved to the
background, when playback paused, or when the app became active again.

Episode, Queue, and Library actions now keep plain labels and roles instead of
asking a SwiftData object for them later. Before an action runs, Earshot checks
that its episode or podcast still exists. The player also releases a removed
episode before background persistence, interruption handling, lock-screen
updates, or end-of-playback work can touch it. Private-iCloud orphan cleanup
warns the player before deleting the loaded episode.

The spoken labels, action order, traits, hints, and focus behavior are
unchanged.

**What to test**

Play an episode, background Earshot for several minutes, and return. Repeat
while paused and while audio is playing. Lock and unlock the phone, use the
lock-screen pause control, and let one episode finish while Earshot is in the
background. Playback should remain stable and resume from the expected place.

While private iCloud sync is active, open the Actions rotor on Inbox, Queue,
and Library rows. On another device, unfollow the same podcast or otherwise
remove the row. Return to the first device and try the rotor again. The row may
disappear, but Earshot must not close. Confirm the action names and order still
match your Quick Actions settings.

If Earshot closes unexpectedly, submit every TestFlight crash report and tell
us the approximate time, device, episode, whether audio was playing, and
whether the app was foregrounded or backgrounded.

Kashe left the phone in her pocket between two visits. The episode had paused
under a voicemail, iCloud had tidied a show she no longer followed, and the
afternoon had moved on without asking permission.

At the next stop she opened Earshot and waited for the little silence where an
app decides whether it remembers you.

The episode was still there. The play button worked. Nothing announced itself
as a victory.

That was the point.

---

### Chapter 68 — Build 211

*The library learned to wait—and to speak your way*

**What’s new**

This build brings two features worth putting through their paces.

Large OPML imports now remember where they stopped. If a listener reaches the
free ten-podcast limit, Earshot safely keeps the remaining feeds and folder
structure. After a verified Earshot Plus purchase or restore, the import
continues automatically—no hunting for the file again, no duplicated
subscriptions, and no lost folders. Pending work can also be continued or
discarded from Settings > Data.

VoiceOver listeners can now decide exactly how episode rows sound. Settings >
Accessibility adds independent controls for podcast name, published date,
download or streaming status, and duration or time remaining. Episode and
Library podcast descriptions can be Off, Brief, or Full. The same choices
follow you through Inbox, Queue, Downloads, folders, search, podcast episode
lists, and multi-select.

**What to test**

Import an OPML file containing more than ten feeds and nested folders. Without
Earshot Plus, confirm ten import and the remaining count is correct. Dismiss the
paywall, relaunch, and continue from Settings > Data without selecting the file
again. Test purchase, restore, discard, offline recovery, and force-quit
recovery. Report any duplicate feed or folder membership.

With VoiceOver on, change every row-detail toggle and each description mode.
Check multiple lists. Speech should update immediately, stay accurate, contain
no raw markup or repetition, preserve actions and focus, and remain fast while
scrolling.

Also exercise playback, background audio, downloads, queue state, and upgrading
from 1.1.0. Send every crash report and include the screen, action, and
approximate time.

Kashe arrived at the station with a library too large for one crossing. Earshot
carried ten shows aboard, marked the place, and promised the rest would not be
forgotten.

Later, access verified, the doors opened again. The remaining voices filed into
their old folders without doubling back.

On the ride home, Kashe tuned each episode row: less chatter here, more context
there, every detail arriving in the order she chose.

For once, the library did not decide how much to remember—or how much to say.
She did.

---

### Chapter 69 — Build 212

*The note beside the door*

**What changed**

Build 212 starts Listening Places, Earshot's open folder connection with QUILL
Cast. Choose a folder in iCloud Drive, Dropbox, or another Files provider, and
Earshot writes this device's positions and played state there. Readable podcast
and episode names are optional and off by default. Version 1.2.0 writes only;
reading another device's changes is planned for 1.2.1.

Clear Queue now keeps removed episodes from returning to Inbox. With Delete
downloads when done enabled, Clear Inbox removes those downloads without
marking episodes played. Older iCloud data can no longer rewind the Library's
Published order. Automatic and manual feed refreshes now share one in-progress
state, so Refresh Library reports ongoing work and cannot start a competing
refresh that may create duplicate candidates.

**What to test**

Choose Listening Places folders in iCloud Drive and another Files provider if
available. Play, seek, pause, and mark episodes played. Confirm the device file
keeps updating and the selected folder survives relaunch. Readable names should
appear only when enabled. This build should not import another device's changes.

Add Inbox episodes to Queue, use Clear Queue, and confirm they do not return.
Repeat with the VoiceOver Actions rotor. With Delete downloads when done on,
download an Inbox episode and clear Inbox; confirm the download leaves but the
episode is not played. With the setting off, confirm the download remains.

Sort Library by Published with iCloud active and refresh. New shows should move
promptly. After a cold launch, Refresh Library should say “Refreshing library”
and be unavailable during automatic work. Report duplicate listings or
downloads. Test launch, background return, playback, and VoiceOver response.
Submit every crash report with the approximate time and action.

Kashe listened in the car, at the kitchen table, and sometimes from the Mac
while the phone charged by the door. Each place remembered part of the day, but
none could leave the others a note they all understood.

She chose a folder and let Earshot write down where this phone had been. Not a
private code and not a promise that the other places could answer yet. Just an
open note beside the door, ready for the next voice to read.

Renata asked whether that counted as synchronization.

“It counts as introducing yourself,” Kashe said. “Listening comes next.”

---

### Chapter 70 — Build 213

*The shelf that held*

**What changed**

Build 213 makes Earshot more resilient when iCloud changes the library while
the app is already using it. Inbox cleanup and automatic download deletion now
work from stable episode identifiers instead of retaining SwiftData objects
across asynchronous work. If iCloud removes an episode during cleanup, Earshot
skips that vanished item instead of trying to update or delete it again.

The Inbox screen also avoids keeping a stale fetched episode alive while it
awaits repository work. These changes target recent crashes involving SwiftData
objects that had become invalid after an iCloud merge. No spoken labels, rotor
actions, focus behavior, or user-facing workflow has changed.

**What to test**

With iCloud sync enabled, launch Earshot repeatedly and move it between the
foreground and background. Browse and clear Inbox items, especially while
another device is changing the same library. Turn Delete downloads when done
on, download an Inbox episode, then clear Inbox and confirm the download is
removed without marking the episode played.

Also repeat the Listening Places, Clear Queue, Library Published sorting, and
refresh tests from build 212. Try an iCloud Drive folder and a Dropbox folder
that Files has fully loaded. Confirm the device file updates after playback and
the folder remains selected after relaunch.

If Earshot closes unexpectedly, submit every TestFlight crash report and tell
us the approximate time, screen, action, whether iCloud was enabled, and whether
another device was active.

Kashe returned to the library after the shelves had shifted overnight. A book
she had meant to put away was already gone—not misplaced, simply carried to a
different room by someone working from the same list.

This time she did not reach for the empty space. She checked the number on her
note, saw that the shelf had changed, and continued with the books still there.

Renata watched her close the ledger without crossing anything out twice.

“You trust the room now?” she asked.

“I trust it to change,” Kashe said. “That is different.”

---

### Chapter 71 — Build 232

*The queue that asked first*

**What changed**

Build 232 makes long listening sessions easier to control. Repeated skips and
near-end seeks no longer bounce backward. Podcast pages have in-place episode
search. Rows can show time remaining, and VoiceOver speaks it only when that
Accessibility option is enabled. Transcripts can be exported as timestamped,
speaker-aware Markdown.

Downloads now ask before doing large work. Download All handles at most 50
eligible episodes per request and reports exactly what started, was skipped, or
was deferred. Cancel active downloads stops unfinished transfers without
deleting completed files. Clear All Downloads says approximately how much
storage it will free. Optional completion notifications open the podcast feed.

The full player can dismiss after the last episode ends. Remove from Inbox no
longer marks an episode played. Quick Actions can be removed, restored, and
reordered without dragging. Siri and Shortcuts can skip forward or back. For a
legacy unsecured audio link, Earshot first tries HTTPS silently; if that fails,
it asks before playing and remembers that podcast's approval on this device.

**What to test**

Near an episode's end, skip forward and back repeatedly and scrub into the last
few minutes. The position must not jump backward. Search a podcast, change its
heard filter and sort, export a transcript, and check time remaining with its
Accessibility option both off and on.

Choose Download All with more than 50 eligible episodes. Confirm only 50 start
and the final counts are exact. Cancel active downloads and confirm finished
files remain. Before clearing downloads, check that the episode count and
approximate storage are announced. Test the optional completion notification.

Also try Remove from Inbox, Quick Action editing, Siri skip in both directions,
and natural completion of the final queued episode with player dismissal on.
If you encounter the unsecured-audio warning, verify Cancel stops and Play
episode works without another warning for that podcast on this device.

Kashe had eight hundred voices waiting and one careless tap between them and
her phone's storage. This time Earshot counted the first fifty and asked.

She canceled halfway through. The finished episodes stayed. The unfinished
ones stopped. Even the space she could recover had a number.

Renata asked whether that felt slower.

“No,” Kashe said. “It felt like I was the one holding the button.”

---

### Chapter 72 — Build 239

*The day found its own volume*

**What changed**

Build 239 gives listening routines a little more shape. Episode Quick Actions
can open the existing download-count, queue-age, and podcast-speed controls
directly, with VoiceOver focus on the adjustable control. Queue options can
save the current order as a lineup and apply it later without throwing away
episodes that are already waiting.

Playback adds Volume Boost levels from Off through High, globally or per
podcast, without changing the system volume. Silence trimming now shortens
quiet gaps while audio plays and keeps the saved episode position honest. The
old Voice Enhance switch is gone because it changed the audio session and made
playback mono without actually enhancing speech.

Transcript metadata can show speakers, timestamps, or both. The choice updates
the transcript itself and Markdown exports from the viewer or episode Actions.
VoiceOver keeps each transcript segment together and speaks times naturally.

**What to test**

Use episode Quick Actions to open each editor. Focus should land on its native
adjustable control. Save a Queue lineup, change the Queue, then apply it. Saved
available episodes should move to the front in order, other queued episodes
should remain, and Earshot should announce applied and skipped counts.

Try every Volume Boost level during playback, then set a different level for
one podcast. Turn silence trimming on and off during speech with real pauses.
Audio should respond live, remain stereo, and resume at the expected saved
position. Also check ordinary playback speed, background audio, and VoiceOver
responsiveness.

On a podcast with a supplied transcript, try Speakers only, Timestamps only,
and Speakers and timestamps. Check the live transcript, its VoiceOver speech,
an export from the viewer, and an export from episode Actions. Each place should
contain only the metadata you selected.

Kashe saved a lineup before the first drive, news first, the long interview
after lunch. The order stopped being another thing she had to rebuild between
doors.

One host spoke softly, so she raised that show without touching the phone's
volume. Another left pauses long enough to make her check whether playback had
stopped. Earshot tightened the gaps and kept going.

That evening she exported a transcript with speaker names and no clock beside
every sentence. Renata asked why that mattered.

“Because I asked for names,” Kashe said. “Not a stopwatch.”

---

### Chapter 73 — Build 240

*The clock moved back to the margin*

**What changed**

Build 240 makes transcript styles work with more podcast providers. When a feed
offers several transcript versions, Earshot prefers structured JSON, WebVTT, or
SRT instead of treating an HTML page as plain text. Listeners still see only the
readable transcript, never the source JSON.

For episodes already pointing to HTML, semantic cue times become structured
timestamps. Speakers only can hide them, while either timestamp style can show
them. A clock time spoken in the conversation, such as “meet at 10:30,” stays in
the text. The live transcript and both Markdown export paths share the same
choice. VoiceOver keeps one stop per segment and speaks displayed times
naturally.

**What to test**

Open a followHIM transcript and another podcast transcript if available. Switch
among Speakers only, Timestamps only, and Speakers and timestamps. Speakers
only should contain no provider cue times. Timestamp styles should show them,
and VoiceOver should speak them naturally without splitting a segment into
extra stops. Speaker names should appear only when the provider supplies them.

Check an older episode and a newly refreshed one. The transcript must remain
readable, with no JSON syntax on screen. Confirm that a time actually spoken in
the episode remains part of its sentence. Export from the transcript viewer and
from episode Actions; each file should match the selected style.

Kashe opened a transcript from a show Paul had mentioned in passing. The words
were fine, but every paragraph carried a clock at its shoulder.

She chose speakers. The clocks stayed. She chose timestamps. Nothing changed.
That was not a preference. It was decoration pretending to be one.

The next time she opened it, the clocks moved when she asked and disappeared
when she did not. Later, a host said to meet again at 10:30. That time remained.

Kashe smiled. “That one belongs to the sentence.”

---

### Chapter 74 — Build 241

*The list kept its word*

**What changed**

Build 241 fixes two places where Earshot could say one thing and do another.
After an episode is marked played, including with Mark All as Played, it no
longer remains under New episodes when you return to an Inbox or folder. Earshot
checks the episode's current saved state before showing the row and refreshes
the list when navigation brings it back on screen.

Podcast playback now uses iOS's spoken-audio mode. Earshot pauses when Siri or
another short spoken prompt takes over and resumes only when iOS permits it. If
you explicitly pause during the interruption, Earshot respects that choice and
stays paused.

**What to test**

Open an Inbox or folder, enter a podcast, and mark one new episode played. Go
back and confirm it is gone from New episodes. Repeat with Mark All as Played,
including a podcast with several new episodes. No played row should linger even
if VoiceOver already announces it as Played. Check the global Inbox and a
folder-filtered Inbox.

While a podcast is playing, ask Siri a question that produces a spoken answer.
The podcast should pause instead of speaking underneath Siri, then resume after
Siri finishes when appropriate. Repeat and tell Siri to pause, or pause Earshot
during the interruption. Playback should remain paused. Also check Bluetooth,
AirPlay, background playback, and ordinary play and pause.

Kashe cleared the morning news before pulling away from the curb. One episode
stayed under New, calmly calling itself played. She went back, tried again, and
found the same contradiction waiting.

On the drive to her next client, she asked Siri when the pharmacy closed. The
answer arrived on top of two hosts finishing a sentence.

That evening she sent Renata both problems in one message.

The next morning, New meant new. On the road, the hosts stopped while Siri
answered, then continued when the car was quiet again.

Kashe listened for a moment. “Taking turns,” she said. “We learned this in
kindergarten.”

---

### Chapter 75 — Build 242

*The shelf stayed still*

**What changed**

Build 242 hardens two data paths that could make Earshot stall or crash. If
cleanup merges or deletes a duplicate episode while the player still holds it,
Earshot now unloads that episode before SwiftData invalidates the row. Play,
pause, resume, position, and speed updates also confirm that the saved episode
still exists before using it.

Cloud sync reconciliation now runs in its own background SwiftData actor instead
of on the main actor. Large libraries and incoming iCloud changes should no
longer compete with navigation, playback controls, or VoiceOver. The same data
still syncs. This build does not add analytics, change Earshot's data model, or
change its privacy behavior.

**What to test**

Start an episode, move around the app, refresh its podcast, and use play, pause,
and resume from Earshot, the Lock Screen, and Bluetooth controls. Unfollow a
show while one of its episodes is loaded. Earshot should stop cleanly, with no
crash or delayed crash.

If you use Earshot on more than one device, change an episode's played state,
position, queue status, or podcast settings on one device and confirm the other
catches up. During launch and sync, move through a large Library or Inbox with
VoiceOver. Focus and speech should remain responsive.

Kashe was halfway through a show when the app went quiet. Not paused. Gone. By
the time she reopened it, everything looked ordinary enough to make the crash
feel imaginary.

Later, her phone caught up with changes from the Mac while she moved through the
Inbox. VoiceOver kept speaking. The player kept its place. Nothing asked her to
wait while a shelf rearranged itself.

She tapped Pause, then Play.

“Still there,” Kashe said. “Good.”

---

Chapter 76 — Build 243

The shelf learned what to leave alone

What changed

Episode filtering is experimental in this build, and I definitely want your
feedback. Each podcast now has filtering options in Podcast Settings. Rules can
match an episode title with plain text or a wildcard pattern and can use a
minimum or maximum duration. Matching is case-insensitive unless you turn that
off.

Preview checks the newest 50 episodes even while Filter new episodes is off. If
you turn the switch on, future refreshes apply the rules automatically. When you
save an active filter, you can also apply it once to episodes already in your
Inbox or Queue. Filtered episodes stay in the podcast's library. Downloads,
played state, and listening position are preserved.

If keep-matching rules reject every new candidate in one refresh, Earshot saves
a warning in Podcast Settings. This is a safety check for feeds that change
their titles or stop supplying durations.

What to test

Open a podcast, choose Podcast Settings, then Episode Filters. Add title and
duration rules and compare Preview with the episode list. Try both filter
matching and keep matching. Preview should update before the main switch is on.

Turn Filter new episodes on, save, and choose whether to apply the rules to
existing episodes. Matching existing episodes should leave the Inbox or Queue
but remain in the podcast's episode list. Refresh afterward and confirm new
episodes follow the same rules. Also try a feed with short segments, where more
than ten items may arrive together.

Please send feedback from Settings. I especially want to know about a preview
that disagrees with the saved result, an episode that disappears from the
podcast library, an unexpected Queue change, a warning that is missing or
wrong, or any VoiceOver wording or delay that gets in your way.

Kashe opened the morning show and found six clips around the interview she
wanted. The clips were useful to somebody. They just were not useful to her.

She made one rule, listened through the preview, and saved it. The Inbox grew
quiet without pretending the other episodes had never existed.

Renata asked if she trusted it.

“It says experimental,” Kashe said. “So I am experimenting.”

---

Chapter 77, Build 247

The check-in you can hear and feel

What changed

This refresh work is experimental, and I definitely want your feedback. Earshot now checks podcasts in a rolling order that favors the shows waiting longest, while reusing feed responses when a publisher says nothing has changed. The Inbox and Library show live refresh progress without becoming buttons. VoiceOver can move to that status when you enter either tab, and the status remains available if you flick away.

When a feed fails, Feed Refresh shows which podcast failed and offers the same podcast actions available from the Library, including Unfollow. Earshot also recovers from stale or interrupted refresh state instead of continuing to report work that already ended.

Refresh completion now feels like a quick paired tap. Starting or resuming playback feels more like pressing a physical control, with a firm beginning and a short soft tail. You can turn these cues off with Haptic feedback in Accessibility settings.

What to test

Leave Earshot in the background, return later, and open the Inbox or Library. Listen for useful refresh status, confirm that focus does not trap you there, and check whether newly published episodes arrive sooner and more consistently. Try a manual refresh too, including when feeds have not changed.

If a feed fails, open Feed Refresh and make sure you can identify the podcast, use its actions, and Unfollow it if you choose. The completed or interrupted summary should agree with what actually happened.

Play, pause, and resume from Earshot, the Lock Screen, and your usual headphones. Try the refresh completion cue and the playback press, then turn Haptic feedback off and confirm both become quiet. Please send feedback about refresh speed, misleading status, missing episodes, VoiceOver focus, failed-feed actions, and how either haptic feels.

Kashe used to open the Inbox and wonder whether the morning had been quiet or the app had simply missed it. Waiting without an answer was worse than waiting.

This time the Inbox told her it was checking. She flicked past the message and kept moving. A quick pair of taps met her hand when the work finished. Later, Play landed with a firmer touch and softened away.

She sent Renata a message before she could decide it was too small to mention.

“I can tell what it is doing now,” she wrote. “I am still watching whether it does enough.”

---

Chapter 78, Build 248

The aisle beside the search box

What changed

Add Podcast now lets you browse Apple Podcasts categories and their subcategories. Open a category to see podcasts, then open a show, follow or unfollow it, and use the same details and actions you get from search.

The screen is cleaner too. Search sits directly below the heading, before the RSS feed option. VoiceOver no longer calls every expandable category a heading or repeats “result one of” on each podcast. It announces the result count once instead.

Podcast descriptions in search and category results now follow your Podcast list details choice under Settings, Accessibility. Choose Off, Brief, or Full just as you do for the Library. Descriptions load from each podcast feed, so some may arrive a moment after the first results appear.

Marking the episode currently playing as played now removes it from Unheard and offers Mark as unplayed. Removing an automatically queued episode now keeps it from returning and downloading again after refresh.

What to test

Open Add Podcast and browse several categories and subcategories. Make sure expanding and collapsing categories is clear without extra heading speech. Open a podcast, follow or unfollow it, and confirm the detail screen and actions match a podcast found through search.

Search for a podcast and listen through several results. You should hear the total once, not a position on every row. Under Settings, Accessibility, switch Podcast list details among Off, Brief, and Full. Check the Library, search results, and category results after each choice. Tell me about missing or stale descriptions, slow VoiceOver navigation, confusing category names, or any result that behaves differently depending on how you found it.

Mark the playing episode as played and check Unheard and its action. Remove an auto-queued episode, refresh, and confirm it stays out and does not download again.

Kashe had a list of shows she meant to look up. The list lived in her head, which meant it was excellent at collecting names and poor at returning them.

She opened Add Podcast to search for one and found categories beside it. Fiction led to Actual Play, then to a show she had never heard Renata mention. She listened to the description, opened the details, and followed it.

Later, Renata asked what she had searched for.

“I didn’t,” Kashe said. “I took the aisle beside the search box.”

---

Chapter 79, Build 249

The shelf without a membership card

What changed

Discovery is now a place where you can stay and listen, not just a short stop
before following a show. Open an unfollowed podcast to browse its available
episodes, search episode titles and descriptions, and sort newest or oldest
first. Each episode can play immediately or be added to and removed from the
queue. None of those actions follows the podcast or downloads its episodes.

If you later follow that podcast, Earshot promotes the same catalog record into
your Library instead of making a competing copy. Queue membership, played state,
listening position, and other local state remain attached. Large OPML imports
also continue reporting progress as they stream into the Library.

Build 249 fixes the crash reported from build 248. If playback finishes or
removes an episode while iCloud is applying queue changes, reconciliation now
works from plain snapshots and commits through the app's current data context.
The completed episode should stay gone instead of returning or leaving a stale
relationship that SwiftData can crash on.

What to test

Find a podcast you do not follow. Browse far beyond its newest five episodes,
search for a word from an older title or description, and switch between newest
and oldest. Play an episode, add it to the end of the queue, remove it, and add
it again. Confirm the podcast remains unfollowed until you explicitly choose
Follow. Then follow it and confirm the queued episode and listening position
survive in the Library.

With iCloud sync active, finish a queued episode while moving or removing other
queue items. Let sync complete, close Earshot, and reopen it. The finished
episode should not return, queue order should remain sensible, and Earshot
should not crash. If you use two devices, repeat while the other device changes
the queue.

Kashe opened a show a client had mentioned and found three years of episodes.
She searched for the guest's name, put one interview at the end of her queue,
and left the Follow button alone.

The interview finished between visits while her other device caught up. That
evening she opened Earshot again. The episode was still finished. The show was
still not in her Library. Both were exactly where she had left them.

Renata asked whether she had found a new podcast.

“I found one episode,” Kashe said. “I don't need a membership card for the
whole shelf.”

---

Chapter 80, Build 250

The episode that came back different

What changed

Podcast publishers sometimes replace a broken audio file without changing the
episode's identity or publication date. Earshot used to see that as the same old
episode and keep its original audio. A Library refresh now rechecks a bounded
set of recent and active episodes, updates the existing record, and replaces a
stale download without losing played state, Inbox state, queue position, or your
listening place.

If a downloaded copy cannot play, Earshot removes that copy and tries the
current feed audio once. If the publisher's change cannot be detected
automatically, the episode Actions menu and Now Playing screen now include
Refresh episode audio. It fetches that exact episode again and preserves your
listening state.

Downloads also reject empty responses and web error pages. A download that
finishes late after an episode was corrected can no longer overwrite the newer
audio.

What to test

Refresh a show that recently replaced broken or missing audio, then play the
existing episode without unfollowing and following the show again. If you saved
the broken copy for offline listening, confirm Earshot replaces it and that the
new copy plays.

Try Refresh episode audio from an episode's Actions menu and from Now Playing.
Before refreshing, move into the episode and note whether it is played, in the
Inbox, or in the queue. Confirm those choices and your listening place remain
unchanged. If recovery still fails, confirm Earshot says what happened and the
message remains reachable on Now Playing. Please report the show and episode if
you find a publisher correction Earshot still misses.

Kashe started an episode in the driveway and heard nothing. The timer moved,
but the voices did not. Her old answer would have been to unfollow the show,
follow it again, and hope her place survived the trip.

She opened Actions and chose Refresh episode audio. The same title returned,
this time with two people already halfway through an argument. Her place was
still there too.

Renata asked what had changed.

“Apparently the episode,” Kashe said. “It just forgot to introduce itself.”

---

Chapter 81, Build 251

The Saturday shelf and the quiet hallway

What changed

VoiceOver navigation should stay responsive from a cold launch and while
Earshot is refreshing or applying iCloud changes. Startup maintenance, tab
badge counts, and other database work no longer repeatedly occupy the path
VoiceOver needs for flick navigation. Inbox and Settings received extra work
because that is where the delay was easiest to reproduce. Spoken labels,
actions, and focus behavior are unchanged.

The Queue's folder grouping now respects an episode filed directly into a
folder. If a podcast normally belongs to Morning but one long episode belongs
to Saturday, that queued episode appears under Saturday. Its direct episode
folder wins over the podcast's default folder. The visible group, group actions,
reordering, and playback advancement now all use that same answer.

What to test

Turn on VoiceOver, force-quit Earshot, and open it from a cold launch. Begin
flicking immediately. Visit all five tabs, then spend extra time moving through
Inbox and Settings. Also try explore by touch and repeat while a refresh or
iCloud update is settling. Each flick should move promptly and consistently;
there should not be a period where explore by touch works but flicks are mostly
ignored. Please report the tab, what Earshot was doing, and whether the delay
started immediately or after a moment.

Next, use a podcast assigned to Morning. Add one of its episodes to the Queue,
then file that individual episode in Saturday. Set the Queue to Group by folder.
The episode should appear in Saturday, not Morning, while the rest of the
podcast remains in Morning. Confirm Library, Saturday still shows it. Try Play
Group, moving within the group, letting playback advance, closing Earshot, and
opening it again. Every place should continue to agree that this episode is in
Saturday.

Kashe opened Earshot before the kettle had decided to boil. She flicked through
the Inbox, crossed Settings, and came back without waiting for the hallway to
clear.

One long interview still belonged to Saturday, even though its show woke her
every morning. In the Queue, Saturday finally kept the episode she had given it.

Renata asked whether anything dramatic had happened.

“No,” Kashe said. “The doors opened when I touched them, and the shelf remembered
what I put there.”

---

### Chapter 82 — Build 256

*Kashe keeps long interviews for later, and expects later to remember where she stopped.*

**What to test:**

In Podcast Settings, rename a show. Check Library, search, Queue, and the player, then refresh and reopen Earshot. Your name should stay. Restore the publisher's name. With private iCloud, check both changes on another device.

With VoiceOver hints on, focus artwork, Skip back, and Skip forward. Listen for the hints. Use Previous in Queue and Next in Queue: they should follow the displayed grouped order, leaving skipped episodes unplayed in place with saved listening positions. Neither wraps. Double-tapping Skip still moves within the episode. Check artwork and menu actions, then repeat with hints off.

Try Mark as played and next in Queue on a queued episode. It should mark it played and move on. Previous and Next work with automatic advance off; manual episode starts still cancel sleep timers.

In Settings, Playback, confirm Wrap Queue to remaining episodes starts off. Enable it and finish the last queued episode with earlier unplayed items remaining: playback should return to the first eligible item. Finished episodes must not return. Repeat with Stop after this episode, a sleep timer, and automatic-advance stop settings; those stops must win.

In Now Playing, find the larger playback controls near the middle, with position above and AirPlay and Show notes side by side below. Scroll artwork and title above, and chapter, speed, timer, and details below. Controls should stay in place. Try AirPlay and notes; absent notes leave Show notes unavailable in place. Explore the enlarged slider area by touch and adjust it with VoiceOver. Artwork retains its actions. Small screens with large text adapt. On opening, focus must not jump later.

Explore More options, Library/Queue options, and grouped Settings. Find your frequent controls and row actions. Choose Clear Queue, then Cancel: nothing should be removed. Check focus after menus and sheets close. Report trouble.

Kashe had twelve minutes to leave and forty minutes of interview. She moved to the next episode. The interview stayed unfinished, in place.

That evening the same answer waited. After reading the notes she found Pause where her hand expected it, and set the phone beside the windowsill speaker. She checked her place once more before leaving it there. Trust had improved faster than the habit.

Before bed she chose Stop after this episode. Tomorrow was allowed to keep something.

---

### Chapter 83 - Build 261

*Kashe wants yesterday's interviews, but not yesterday's news.*

Kashe gave the news show one place in her Inbox. After refreshing, the latest bulletin had it. The older download was still in Downloads. Two shelves, she decided. She could work with that.

The interviews were different. She opened their folder and chose Play unheard oldest first. A conversation from one show led into another she'd been meaning to hear for months.

Renata called while Kashe was folding towels. The podcast waited through the call and a search for the towel that had fallen behind the chair. When she resumed, the same voice came back.

"Still listening to last winter?" Renata asked later.

"I'm catching up in order. That's different from being behind."

She folded the last towel and left the argument unfinished.

What to test

Change a podcast's Inbox episode limit from unlimited to one, then immediately move to the next control with VoiceOver. The adjustment should feel responsive. Refresh: only the newest eligible Inbox episode should remain. Older downloaded audio should stay in Downloads. No Limit for age does not disable the count limit.

For downloads only when you queue episodes, turn automatic downloads of new episodes Off and automatic downloads of queued episodes On. Check Download all feedback for accepted requests, Wi-Fi waits, and failures. The offline workflow guide explains the separate settings.

In Library, open a folder and choose Play unheard oldest first, then Check feeds and prepare. Try a large folder while browsing and typing. More than 50 episodes asks for confirmation. Check oldest-first playback across shows, status, cancellation, and returning to your original Queue. Preparation is not Download all, and unavailable publisher archives cannot be restored.

Test folder playback while locked or backgrounded, after another audio app interrupts, and after reopening Earshot. Check saved places, sleep timers, Stop after this episode, and retry or skip for missing audio.

Play a downloaded episode, pause with AirPods or VoiceOver's two-finger double tap, wait at least 15 minutes while using the phone normally, then resume the same way. Earshot should resume its saved episode. Report if another app starts, Control Center says Not Playing, or anything feels slow.

---

### Chapter 84 - Build 262

*Kashe saves plenty for later. Sometimes she means to let one go.*

**What to test:**

In Settings, Downloads, turn on Delete downloads when done. Remove a downloaded episode from Inbox. It should leave Inbox and Downloads while remaining unplayed in the podcast's episode list. Check the setting description and offline workflow guide for the updated explanation.

With that setting on, try Remove from Inbox, Clear inbox, and Mark as played on episodes whose downloads are waiting or still running. Those downloads should stop and stay removed when the connection returns. Repeat with completed downloads. Only Mark as played should mark an unplayed episode played.

Also try Remove from queue and Clear queue with unfinished downloads. With cleanup enabled, those downloads should stop too. Repeat these actions with Delete downloads when done off: downloads should remain, and pending transfers may continue normally.

Keep cleanup on and lower a podcast's Inbox episode limit. Episodes removed by that automatic limit should still keep their downloaded audio. Please report any download that stays after manual cleanup, returns later, or disappears when it should stay.

Kashe was sorting the side pocket of her work bag when the little stone fell into her palm. A client had pressed it on her months ago, smooth on one side, rough on the other. She put it back. The three old receipts could go.

On the phone, an interview she'd kept postponing was still in her Inbox. She read the description again and knew she wasn't going to listen. Removing it used to leave a second chore waiting in Downloads. This time the file went with it. In the show's list, the episode still said unplayed.

She checked once more. Letting something go wasn't the same as having finished it. She liked being able to leave that distinction alone.

Her thumb found the stone through the pocket. That could stay another month. She zipped the bag and went to her next client.

---

### Chapter 85 - Build 263

*Kashe can be tired without being quite ready to stop listening.*

**What to test:**

In Now Playing, focus Playback speed with VoiceOver hints on. It should say “Double-tap to choose a custom playback speed.” Double-tap, enter 0.98, and choose Apply custom speed. Try This podcast and All podcasts, then reopen the options to check the saved rate. Flicking up or down should still change the rate and speak the new value. Quick choices, including 1.25 and 1.75, should play at their stated speeds.

Flick from the last Inbox or Queue episode to the mini player. It should say “Mini player” before the episode title and podcast name in one stop. Double-tap to open the full player. Check that its separate playback buttons remain reachable.

In More options, turn on Reset sleep timer on interaction and start a countdown. After some time passes, try VoiceOver navigation, adjusting controls, scrolling, and typing. The countdown should restart from its selected duration without interrupting speech. Starting another episode should restart it too. Any added extension is replaced by the selected duration on the next interaction.

Lock the phone and leave it alone: the timer should still stop playback. Cancelled timers must stay off. Turn reset off and check the original countdown behavior. End of episode should still stop at the episode boundary. Please report anything that resets unexpectedly or fails to reset.

The needle had found the hem again, but Kashe had lost the sentence. She backed up the interview and slowed the voice a little. There was no prize for getting through either job quickly.

Her work trousers needed three more stitches. She had been saying three for the last ten minutes. Beside her, the small speaker carried on while she checked her place and gave the night a little longer.

Renata's message asked whether she was still awake.

“Technically,” Kashe dictated. “The trousers are doing most of the work.”

She finished the seam, put the needle away, and left the phone alone. Tomorrow's first visit was early. The interview could keep the rest of its questions until then.

---

More chapters added here as Earshot ships.

### Chapter 86 - Build 264

*Kashe finds one small thing she can finish before leaving the house.*

**What to test:**

Open a followed podcast, then Podcast settings. Find Unfollow at the bottom of the settings. Activate it and check that the confirmation names the podcast and explains that its episodes will be removed. Cancel first: the podcast and its episodes should stay unchanged.

Try again with a podcast you are ready to remove. Confirm Unfollow. Its settings and episode list should close, leaving you in the Library. With VoiceOver, check that focus lands somewhere useful and that you can keep navigating. Try this at your preferred text size too. Existing Unfollow actions on podcast rows should still work.

This is still version 1.2.2, now build 264. Custom playback speeds, the optional sleep timer reset, and the mini player announcement from build 263 are included.

Kashe had followed the show because Renata said there was one interview she would like. Renata had been right about the interview. The forty-seven episodes after it were nobody's fault, but they were still there.

She opened the podcast's settings and found Unfollow at the bottom. The question named the show. She cancelled once, checked that she had listened to the interview, and came back.

This time she confirmed.

Her Library was a little shorter. The kitchen still needed attention, and her work bag had somehow acquired another receipt, but neither of those had a button.

She sent Renata a message before leaving.

“Finished that interview you recommended.”

“Which one?”

Kashe checked the date.

“I'm choosing not to answer that.”

---

### Chapter 87 - Build 265

*Kashe has already heard the episode. She would still like to know what the warning means.*

The podcast had a warning beside it, but yesterday's interview was still on her phone. She had listened to it while folding the towels. She remembered disagreeing with the guest about nearly everything.

Downloads said nothing had failed. That should have been reassuring. Instead, she went back and read the warning again.

This time Feed Refresh explained that Earshot hadn't been able to check for new episodes. The interview was fine. There might not even be another episode yet.

She chose Retry feed check. The publisher was still having trouble, and Earshot said so. Later, she tried once more. The check succeeded, found nothing new, and cleared the warning.

There was no interview to catch up on and no file to rescue. Kashe put the phone down and finished the towels. She could disagree with somebody else tomorrow.

**What to test:**

In Settings, Feed Refresh, find a podcast needing attention. Activate its row to open the podcast. Return and choose Retry feed check for that podcast. Check that VoiceOver can reach both controls and reads the result after retrying.

A successful retry should clear that podcast's warning even when there are no new episodes. Other failed podcasts should remain listed. Close and reopen Earshot to check the saved result. Refreshing the podcast from its episode list should also clear a recovered warning.

If the publisher or connection still fails, the warning should remain with a more useful reason, and retry should remain available. Retry controls should be unavailable while another feed check is running. Existing downloaded episodes should remain available.

Download activity now explains that its retry controls are for episode audio and directs feed-check problems to Settings, Feed Refresh. Please report silent results, controls that do nothing, or a warning that remains after a successful check.

---

### Chapter 88 - Build 266

**What to test:**

In Settings, Siri and Search, enable Include Library in Siri and Search. Wait for the searchable episode count, then search iPhone Spotlight for a followed show or recent episode title. An episode result should open its show notes without starting audio.

On iOS 27, say “Play the latest episode of [show name] in Earshot” for a followed podcast. Also try “Play [episode title] in Earshot.” Confirm Earshot is playing, then repeat while locked. Latest means the newest episode already stored in Earshot; the request does not check the feed.

In Shortcuts, add “Play Latest Podcast Episode in Earshot,” select a show, and run it. Try “Resume listening in Earshot” after pausing. Switch shows and return: saved places and queue order should remain intact.

Turn library search off and confirm a new Siri episode request cannot select content. Turn it back on, wait for the count, and retry. If you unfollow a show you no longer want, check that its search results disappear after updating.

On iOS 27, “Suggest episodes I choose to play” is a separate, optional switch, off by default. If enabled, choose Play on an episode row and let audio start. Suggestions may appear during ordinary use; there is no immediate suggestion test. Report failures with the exact command and iOS version.

**Verification notes:**

Spotlight, named/latest playback, locked-phone playback, opt-out/re-enable, and saved positions passed phone checks. All 51 selected iOS 26.5 tests passed, including synthetic queue and cleanup checks. iOS 18 support remains, but execution there is unverified. Apple's receipt of listening donations and suggestion display remain unverified. No new diagnostics were added.

*Kashe's hands are busy. Her phone is within earshot.*

The thermos lid would not move. Kashe hooked a rubber band around it for grip and tried again. She had already packed the bag. This was supposed to be the easy part.

She asked Siri for the latest episode of her news show in Earshot. The familiar voice began while she held the thermos against the counter. Earlier that evening she'd allowed Earshot's library into search. She hadn't been sure she'd use it.

The lid gave. Cold coffee, yesterday's, which explained a few things.

She emptied it, rinsed it, and left the phone where it was. The news carried on. One less thing to pick up before she could finish putting things away.

---

### Chapter 89 - Build 267

**What to try:**

In Library, move through your podcasts with VoiceOver. Each row now includes its unplayed count. Open a show and compare the total. Try a show with one unplayed episode and one you're caught up on. Mark an episode played, return to Library, then mark it unplayed and check again.

In Inbox, unfollow a podcast you're ready to remove. Its episodes should disappear. Flick backward and forward afterward, and check that navigation stays responsive and focus remains useful. Try a show with a large episode list too.

With Queue grouped by folder, use a folder heading's Oldest to newest action. Episodes in that folder should sort without moving the section to the front or rearranging other folders. Start listening and check the order.

Inside a folder, individually added episodes now appear under Added Episodes. Check the help for Save as Lineup and Remove after: Unlimited. Unlimited disables age-based removal; finished episodes still leave Queue.

Known issue: some BBC shows still use insecure audio redirects. Playback can ask for approval, and downloads can fail. This build does not fix that issue. Please include the show, episode, and what happened in your feedback.

**Kashe's story:**

*Kashe has a place for things she might need. Several places, actually.*

The button tin made its familiar rattle when she moved it to reach the thread. She saved buttons from clothes she no longer owned. None had ever matched the one she needed, but throwing them away seemed premature.

Renata called while Kashe was looking for a dark one.

“How's the great clear-out?”

“I've moved the tin.”

“That counts.”

Earshot had a few counts of its own now. Kashe moved through Library and heard twelve unplayed episodes on one show, zero on another. She had finished that one without noticing. Usually she noticed only what was left.

She opened a show with one episode waiting and put it in Queue. There was time for it while she finished the repair.

The button wasn't quite the right colour. It was the right size, and it was already in her hand.

“Found one,” she told Renata.

“For once?”

“I'm choosing to call it preparation.”

---

### Chapter 90 - Build 269

**What to try first:**

Open Settings, Siri and Search, Shortcuts guide. Earshot now has 24 actions and ten supplied shortcuts. Try resume, pause, skip, next/previous chapter, and Clear and Play Next through Shortcuts, the Action button, or a saved gesture. Try outside Earshot and while locked. Use disposable Queue episodes for removal tests. Chapters must already exist in the episode.

Build a shortcut with Get Episodes from Earshot, Queue, Choose from List, then Play Episode. Enable Include Library in Siri and Search for saved content. Also try directory/category discovery, newest/oldest unheard playback, Queue placement/shuffle, speed, volume boost, silence trimming, sleep timers, seeking, and bookmarks. A bedtime shortcut should start playback before setting its timer.

Search Add Podcast for a broad topic. Searches now request up to 200 results; the provider may return fewer. With VoiceOver, start and stop iOS dictation using the two-finger double tap, then move through results. Check for delays and accurate Follow states.

Set a drama podcast oldest first and a news show newest first from Library. Reopen both: each should remember its own order.

In Library options, try Hide caught-up podcasts. In Settings, Appearance, try Badge downloaded unheard episodes. The badge is optional and starts off. Play or remove a download and check the count; disable it and check it clears.

This build reduces repeated work at launch and in Downloads, Chapters, search results, folder pickers, and the ungrouped Queue. Try long lists, switching tabs, changing folder membership, and moving Queue episodes. Check responsiveness, spoken positions, and saved navigation.

BBC insecure audio redirects remain a known issue. Report the show and episode for playback/download failures. For other problems, include your iOS version and exact shortcut or steps.

**Kashe's story:**

*Kashe has already found a place for her phone.*

The phone was in her coat pocket. Her coat was on the chair. She was at the table, holding a needle with enough thread through it that getting up would feel like a defeat.

She had set up a shortcut before sitting down. Resume Listening. One job, which suited her.

The interview returned. Later, a second shortcut moved past a chapter she had heard yesterday. She kept sewing.

Renata called as she finished the hem.

“Have you been productive?”

“One leg.”

“And the other?”

“Still employed.”

---

### Chapter 91 - Build 270

**What to try first:**

Close Earshot from the app switcher, reopen it, and immediately flick VoiceOver focus across the bottom tabs. Then repeat the cold launch and double-tap Queue, Downloads, and Library. Try this three times, especially if you have many downloaded episodes. Tell us whether any pause happens while moving focus, opening a tab, or both.

Check that Inbox and Queue counts still sound normal, without an extra number-only stop. Play a downloaded episode. Confirm your saved launch tab and appearance still take effect, and that changing appearance updates immediately.

This build moves download file checks off the main thread, avoids repeated launch-preference reads, and combines repeated tab-badge updates. Early phone testing feels smoother. A simulator test with 1,500 downloads showed a much shorter UI-thread pause, but a small-library navigation test showed no overall speedup. Your real-library results matter.

These are the changes since TestFlight build 269. BBC insecure audio redirects remain a known issue. Include your iOS version and the show or exact steps when reporting a problem.

**Kashe's story:**

*Kashe has finished both hems. The thread is another matter.*

She found the loose end caught around the handle of her mug. She unwound it, set the mug farther away, and opened Earshot before putting the sewing things back.

Inbox. Queue. Library.

Her thumb had already moved on when she realized she hadn't waited for the next tab to answer.

Renata called while Kashe was folding the trousers.

“Both legs?”

“Both legs.”

“And the sewing things?”

Kashe felt along the table. Scissors, thread, needle case. The button tin was underneath the folded trousers, exactly where she'd decided it wouldn't be in the way.

“Nearly.”

She started an episode and put the scissors away first. The tin could wait until she had a free hand.

---

### Chapter 92 - Build 271

**What to try first:**

Personal Audio is an alpha feature and needs thorough testing. Our local testing has worked, but it hasn't been tested with enough real-world audio files and existing Earshot libraries yet. Please expect rough edges; some things may not work as expected.

If you're upgrading Earshot, first check that your Library, subscriptions, downloads, and Queue are still present, including the Queue's items and order. If Personal Audio is empty, try its Add to Earshot action. Import a file from Files, then try playback, seeking, chapters, and played state. Check the title, artist, and duration when available, and try removing the item. Please report anything unexpected, including missing existing data, import or playback problems, and VoiceOver or focus issues. Include your iOS version and the steps you took.

This build adds a Personal Audio destination in Library and a dedicated screen for importing and playing local audio files. Personal Audio stays on this device and is separate from podcasts.

**Kashe's story:**

*Kashe has a recording for the road. The onions can wait.*

Kashe had saved the recording in Files weeks ago, which was why she could never remember where it was.

Renata had sent it after a client mentioned a soup Kashe used to make. The recording was mostly a list of ingredients, with a pause in the middle while Renata found the right cupboard.

Kashe opened Personal Audio and added the file to Earshot. The title came through. She started it while putting her work bag by the door, then backed up when the recipe reached the part about the onions.

The phone stayed on the counter while she found a pen.

Renata called.

“Did you make it?”

“I found the onions.”

“That wasn't the question.”

“I'm getting there.”

---

### Chapter 93 - Build 272

**What to try first:**

Personal Audio is still alpha and needs thorough testing. Local testing has worked, but real audio files, existing libraries, and different VoiceOver setups can turn up problems. Please expect rough edges and tell us when something doesn't work.

When upgrading from build 271, first check that your existing Library, subscriptions, downloads, and Queue are still there, including the Queue's items and order. Build 272 does not add another database schema change; Personal Audio remains stored on this device.

Open Library, then Personal Audio. With VoiceOver, check that the hierarchy is clear and that each item speaks its useful details and playback state. Open the Actions rotor and try Play now, Mark as played or unplayed, and Delete. Check the confirmation, then cancel if you don't want to remove the item. The touch Actions menu should still work too.

Try Add to Earshot from the empty screen and again after you have an item. Import an MP3 or M4A, play and resume it, seek, change speed, and try chapters if the file has them. Test background and Lock Screen controls. Confirm deleting an Earshot copy leaves the original in Files. Please include your iOS version and steps in any report.

This build refines Personal Audio's VoiceOver actions, item details, and focus behavior. It does not change the V13 data model introduced in build 271.

**Kashe's story:**

*Kashe has found the onions. The recording has more to say.*

The pot was on low. Kashe set the phone beside it and found the recording without searching through Files this time.

VoiceOver said Personal Audio, then the title Renata had given it. Kashe opened the Actions rotor. Play now. Mark as played. Delete.

“Delete?” she said.

Renata was on speaker. “You don't have to.”

“I'm checking what it does.” The confirmation said Earshot would remove its copy. The original would stay in Files. Kashe canceled and went back to the recording.

She backed up to the part about the onions. Renata had added a note about letting them soften before the garlic.

“I found the onions,” Kashe said.

“And?”

“They're still there.”

---

### Chapter 94 - Build 273

What to try first:

Personal Audio is still alpha and needs thorough testing. Local testing has worked, but real files, existing libraries, and different VoiceOver setups can reveal problems. Please expect rough edges and let us know when something doesn't work.

When upgrading from build 272, confirm your Library, subscriptions, downloads, and Queue are still there, including the Queue's items and order. Then try opening Earshot from a cold launch and returning from the background. With VoiceOver, notice how quickly you can reach Main and Now Playing. Include your device, iOS version, and what you were doing if you feel a delay.

In Personal Audio, change the speed on one file, then play a different file and check that it uses the usual default. Return to the first file and check that its own speed is remembered. Reset it and confirm the app's default speed is unchanged. Try the Playback Speed screen and the adjustable Playback speed control with VoiceOver.

This build moves noncritical launch maintenance out of the first interactive moment and keeps Personal Audio speed changes with the file they belong to. No database migration is added.

Kashe's story:

Kashe was listening to Renata's recipe recording again on the drive home. She slowed it down to catch the part about the onions, then moved on to an interview she'd saved for later.

The interview played at its usual speed.

“Good,” she said. “I meant the onions, not everything else.”

---

### Chapter 95 - Build 274

What to try first:

Personal Audio is still alpha. Please tell us if an import fails, a file disappears, or VoiceOver feels slow. Include your device, iOS version, file type, and the steps you took.

Check that your Library, subscriptions, downloads, and Queue are still present after updating. In Personal Audio, import an MP3 or M4A from Files, leave and return to the screen while the import is running, then play the imported copy. Confirm the original file is still in Files. If you use Reset Earshot, check that Earshot removes its Personal Audio copies while the originals in Files remain.

This build protects an import while its screen refreshes and includes Personal Audio copies in a full app reset. It also prepares version 1.2.4 for App Store review. No database migration or VoiceOver wording changed.

Kashe's story:

Renata sent Kashe another recording, this time with the timing for the soup. Kashe added it to Earshot, then stepped back to her Library while the file copied.

When she returned, the recording was there. She played the part about the garlic and opened Files to make sure the original was still there too.

“Keeping both?” Renata asked.

“One for listening. One for when I forget where I put the first.”

---

### Chapter 96 - Build 275

What to try first:

In Settings, Playback, turn on “Keep finished episodes in Queue.” Finish a queued episode and check that it stays in place, marked played. Automatic playback should continue to the next unheard episode, including when Queue wrap is on. Tap a finished episode to replay it. Turn the option off to restore the usual removal behavior for future completions. Download cleanup remains a separate setting.

In Queue, try None, By podcast, and By folder grouping. On an episode’s VoiceOver Actions rotor, Move to top and Move to bottom now act within the displayed group (or the whole list in None). On a group heading, Move Group to Top and Move Group to Bottom move the whole group without changing its internal order. For an exact position, choose Pick up for move on an episode, navigate to another episode in the same group, then choose Drop before or Drop after. You can also pick up a group and drop it before or after another group. Cancel move leaves the order alone. Please tell us if focus jumps, a move lands in the wrong place, or Queue navigation slows on a long list.

Kashe's story:

Kashe came back from a late visit and found the interview she meant to hear had already finished. She'd been listening, mostly. The last bit had gone by while she was carrying bags in from the car.

She turned on the new Queue option and tried again the next day. This time the finished episode stayed where she'd put it. She moved a whole folder of shows to the top, then picked up one interview and dropped it just before the next one she wanted.

“That's where I meant you to go,” she told the phone. Renata, on the call, thought Kashe was talking to her. Kashe let her think so.

---

Chapter 97 - Build 276

What to try first:

If you are coming from build 273 or 274, also try the Queue changes from build 275. In Settings, Playback, turn on Keep finished episodes in Queue. Finish an episode, confirm it stays marked played, and check that automatic playback finds the next unheard episode. In Queue, try None, By podcast, and By folder. Use the VoiceOver Actions rotor to move an episode to the top or bottom of its current group, or move a whole group. Pick up an episode or group, drop it before or after another, and cancel a move. Check order, focus, and responsiveness.

In Discover, open a podcast you do not follow. Set Episode description to Off, Brief, then Full in Settings, Accessibility. Focus its episode rows and check that VoiceOver reads the matching description after the title and details, including for an episode you cannot play. Empty descriptions should add no extra speech.

For a BBC episode that previously showed an insecure-media warning or failed to download, try playback, seeking, and a background download. Its verified media path now stays on HTTPS. Tell us the show and episode if playback or download still fails; other publishers and unverified routes may still show the existing warning.

In Settings, Playback, try Dynamic-range compression at Light, Balanced, and Strong on quiet and loud speech, then turn it Off. Enable Equalizer and adjust Bass, Speech, and Treble with VoiceOver. Compare each band, return it to neutral, then disable EQ. Check that choices persist after relaunch. Try a downloaded episode and Personal Audio, seeking, speed changes, background playback, headphones, Bluetooth, and AirPlay. Report distortion, clipped words, delays, unexpected volume changes, or sluggish VoiceOver. Some streams, including live HLS, may not support these effects.

Behind the scenes, simulator test retries and failure reports were fixed.

Kashe's story:

Kashe had the soup recording on while she put away the last of the dishes. Renata's voice was quiet until a cupboard door closed in the recording. Kashe reached for the phone, found the new compression control, and tried Light. Then Balanced. She went back to Light and replayed the sentence about the garlic.

Renata called as the kettle clicked off.

“Did you make the soup?”

“I found the recipe,” Kashe said. “I'm still deciding what to do with it.”

She left the interview queued for the drive tomorrow. Some choices could wait until she had her coat on.

---

Chapter 98 - Build 277

What to try first:

Open a podcast with more than 100 episodes, switch to All, and choose Select episodes. In Selection options, choose Select all matching episodes. Check that the count includes episodes beyond the first page. Deselect a few you want to keep unplayed, then try Invert selection to select just those exceptions. Invert again before choosing Mark selected episodes as played. Read the confirmation, especially if Delete after played is on. Confirm the exceptions stay unplayed and previously played episodes keep their state.

To undo a played mark, stay on the All filter, select one or more played episodes, and choose Mark selected episodes as unplayed. Confirm they become unplayed without returning to Inbox if you had already cleared them. The existing per-episode VoiceOver Actions rotor also says Mark as unplayed for a played episode when that Quick Action is enabled. Try a search or the Unheard filter and check that Select all and Invert selection use only matching episodes. In Inbox selection mode, try the same commands on a filtered list. Please report count, focus, or responsiveness problems, especially on a large podcast.

Kashe's story:

Kashe had saved three interviews from a show she meant to revisit. The rest of the season had turned into a long list of things she'd already heard while driving between visits.

She selected the whole list, unchecked the three, and marked the others played. Later, she changed her mind about one interview. She found it under All and marked it unplayed again.

Renata asked if the list was finally tidy.

“Tidy enough,” Kashe said. “I left myself something to listen to.”

---

Chapter 99 - Build 278

What to try first:

In Queue options, choose Sort upcoming Queue oldest first. Try a Queue with episodes from several podcasts and different publish dates. The current playing episode should stay first; the upcoming episodes should play oldest to newest. The Queue switches to the ungrouped view so its displayed order matches playback. Check episodes with the same date and episodes without a date: equal dates keep their previous relative order, and undated episodes go last. Try this with VoiceOver and tell us if focus, spoken order, or playback order differs from what you see.

From Inbox, Library, Search, Downloads, or a folder, use an episode's Add to top of Queue Quick Action. If something is already playing, it should remain first and the newly added episode should be next. Later Queue items should stay in order. Check that the Queue switches to ungrouped view and playback continues through the new order. Existing Play next should still work as before. If you customize Quick Actions, look for Add to top of Queue under Available actions; a new Quick Actions setup includes it by default. Please report delays or unexpected focus changes on a large Queue.

If you have not tried build 277 yet, also test Select all matching episodes, Invert selection, and Mark selected episodes as unplayed from a podcast's All view. The description, Queue reordering, finished-episode retention, and audio compression/EQ checks from Chapters 96-98 still need feedback on physical devices.

Kashe's story:

Kashe had queued a week of interviews, but the oldest one was buried near the end. She opened Queue options and sorted the upcoming list by date. The interview already playing stayed put; the others lined up from oldest to newest.

Then Renata sent a short recording she wanted Kashe to hear on the drive home. Kashe added it to the top of the upcoming Queue. When the interview ended, Renata's recording played next.

“You moved me ahead of everyone?” Renata asked later.

“Just for one episode,” Kashe said. “The rest are still waiting their turn.”

---

Chapter 100 - Build 279

What to try first:

Open a followed podcast's settings and find Skip outro under Playback. It starts Off. Set 30 or 60 seconds, then play an episode long enough to leave more than two seconds before that ending. Let it play naturally into the final interval. Earshot should finish the episode once, mark it played, and follow your existing Queue, folder-run, sleep-timer, or stop-after-current choice. Check that the next episode starts when it should and that a finished episode stays in the Queue if you enabled that option.

Seek into the final interval yourself, or resume an episode saved near its end. You should still be able to hear the rest through the real ending. Turn Skip outro Off and confirm playback again reaches the real end. Try a short episode, a download, speed changes, background playback, and relaunch. With VoiceOver, adjust the setting and check its spoken value and focus. Please report the podcast, chosen interval, and episode duration if it finishes too early or fails to finish. This setting skips a fixed ending; it does not recognize ads elsewhere in the episode.

If you have not tried build 278, also check Sort upcoming Queue oldest first and Add to top of Queue. The selection, description, Queue reorder, finished-episode retention, and audio compression/EQ checks from recent chapters still welcome phone feedback.

Kashe's story:

Kashe liked the interview, but the last minute always broke into an ad she did not want to hear again. In the show's settings, she chose Skip outro and set one minute.

On her next walk, the interview ended, the ad stayed unheard, and the next episode began where she expected. Later she moved the playhead back toward the end to catch a line she had missed. Earshot let her listen all the way through.

“Better,” she said, slipping the phone back into her pocket.

---

Chapter 101 - Build 284

What to try first:

This build fixes a VoiceOver delay after unlocking Earshot that could leave the paused player unresponsive, or Library sluggish, for several seconds.

With VoiceOver on, play an episode, pause it, and leave the full player open. Lock the phone, wait five seconds, unlock, then immediately flick through the controls. Repeat three times. Try again from Library and Queue with the episode paused, then with audio playing. Check that speech and navigation respond promptly and that playback, your saved place, and Queue order still behave as expected. If a delay returns, tell us the screen, whether audio was paused or playing, your iOS version, and roughly how long it lasted.

We also confirmed earlier fixes already present in build 279: descriptions read on episodes from podcasts you don't follow, affected BBC episodes play and download, and folder backlog playback works. If you revisit these, try Off, Brief, and Full descriptions in Settings, Accessibility, and a BBC playback/download. Very large folder backlogs can still offer thousands of episodes; improving that experience is future work.

Builds 280-283 were local investigation and verification builds. This TestFlight build includes the accepted unlock fix without the temporary diagnostic recorder.

Kashe's story:

Kashe paused an interview outside her next visit, locked the phone, and put it in her coat pocket. Then she remembered the name she'd meant to check.

She unlocked and flicked. VoiceOver answered. She moved back to Library, locked the phone again, and tried once more.

Renata called while she was still standing there.

“Are you coming in?”

“I'm checking something.”

“What?”

“Whether I have time to be annoyed before the phone answers.”

“And?”

“Apparently not today.”

She found the name, put the phone away, and went inside. For once, the pause had taken exactly as long as she needed.
Chapter 102 - Build 285

What to try first:

Please install this as an update over build 284; do not delete Earshot first. Confirm your podcasts, Queue, playback position, settings, downloads, Personal Audio, and Listening Places are still there.

In Settings > Quick Actions, open Player transport. Add an available skip action by activating it, then try removing and reordering enabled actions. Confirm activating an available action adds it once, and VoiceOver exposes one Add action for available rows and one Remove action for enabled rows. Try configured rewind and fast-forward increments, including 30 seconds, 2 minutes, and 5 minutes. An optional increment matching your primary setting should be absent. Try removing the chapter actions or assigning previous/next chapter to either player button.

Open the player. Check that optional transport buttons appear in order across the row above the playback position slider, use the same control color, and fill the available width. Activate each skip button and confirm the playhead moves by the stated amount. With VoiceOver, check button labels, swipe order, and the slider's position in navigation. If the row overflows, swipe it horizontally to reach the remaining buttons. Increase text size to an accessibility size and confirm the buttons remain fully visible and scrollable.

If convenient, test a download by canceling it and immediately retrying. Confirm the new attempt continues and the canceled attempt does not remove or overwrite it. For Listening Places, use a duplicate or copy of a device file for any recovery/update check; keep your only copy of any personal recording safe. The interrupted-reset recovery path is covered by automated tests; please do not intentionally interrupt a reset on your device.

If something fails, tell me the screen, exact action, VoiceOver or text-size setting, and whether playback, download, or data changed. Automated tests cover migration and recovery behavior, but they cannot replace checking your personal library on your phone.

Kashe's story:

Kashe wanted to jump back two minutes without opening a menu. She added the action to her player, moved it beside the other skip buttons, and tried it during a long interview. VoiceOver found it in the same row, right before the playback position.

Then Renata asked for the chapter they had just passed. Kashe changed the rewind button's VoiceOver actions to include Next chapter, and kept the forward button for the jumps she used most.

“Your buttons have jobs now?” Renata asked.

“They have choices,” Kashe said. “I just chose their jobs.”

---

Chapter 103 - Build 295

What to try first:

Install this as an update over build 294; keep Earshot installed so your library and settings stay in place. In Settings > Quick Actions > Player transport, open VoiceOver Actions for an enabled action. Confirm it shows one Remove action alongside the available move actions. If Remove appears twice or the move actions are missing, tell me the action name and what VoiceOver announces.

Kashe's story:

Kashe was changing the skip buttons before leaving for work. She opened the actions for one of them and heard “Remove” twice. The second one made her stop and check whether she had already removed it.

She went back to the row and opened the actions again. This time there was one Remove, then the choices to move the button. She picked Move up, heard where it had gone, and kept going.

Renata called from the car. “Are you ready?”

“The button is,” Kashe said. “Give me a second.”

Chapter 104 - Build 296

What to try first:

Please install this as an update over build 295. In Settings > Quick Actions > Player transport, open VoiceOver Actions for an enabled button between two others. Move it left, then right. Confirm VoiceOver says the direction and its new position, and that the button moves to the matching place across the player's transport row. Try moving a button at either end and confirm only the available directions are offered. Other Quick Actions lists should still say Move up and Move down.

These horizontal transport controls grew from feedback by Robin and other Earshot users. If a direction, position announcement, or resulting button order does not match, tell me which action you moved and what VoiceOver said.

Kashe was setting up the player before a long drive. She wanted the two-minute skip beside Play, where her hand expected to find it. The actions offered “Move left” and “Move right.” She moved it once, heard its new position, and found it beside Play on the screen.

Renata had asked why a button that moved left was called “Move up.” Kashe tried the new wording at both ends of the row, then opened the Queue actions. Those still moved up and down.

“That one makes sense,” she said.

“The button?” Renata asked.

“Both of them.”

---

Chapter 105 - Build 297

What to try first:

On an Apple silicon Mac, install this over build 296. In Settings > Listening Places, choose a new local folder that is safe to use for testing. Confirm Selected folder changes, the status becomes Ready, and Write Now creates this Mac's file inside Listening Places/devices. Quit and reopen Earshot to check that the selection remains. Then try a separate new iCloud Drive test folder. If you already share a Listening Places folder with an iPhone, test it only after those checks and confirm the iPhone's file stays untouched.

In Send Feedback, turn on the optional system info and check that the preview says Mac and macOS, with the correct macOS version. On iPhone, check that folder selection and the existing iPhone/iOS feedback details still work. If anything fails, tell me the folder type, the exact status text, and whether the folder stayed selected after relaunch. Please do not send a private folder path or file contents.

Kashe's story:

Kashe had a folder for her listening places on the phone. On the Mac, she chose it, heard the error, and tried again. Same error. She stopped there instead of moving files around to make the message go away.

Renata suggested a fresh folder first. Kashe chose one, wrote a snapshot, then reopened Earshot to see whether it remembered. Only then did she return to the shared folder and check that the phone's file was still its own.

“You tested the boring part first,” Renata said.

“The boring part is where my data lives.”

---

Chapter 106 - Build 298

What to try first:

This build is for checking the Listening Places and download fixes before an App Store update. On an Apple silicon Mac, choose a disposable iCloud Drive folder that already has a Listening Places file from another device, if you have one. Confirm Earshot selects the folder, writes a separate file for this Mac, leaves the other file unchanged, and remembers the selection after you quit and reopen the app. If Earshot finds an invalid file where this Mac's file belongs, it should leave that file untouched and explain the problem. Please test with a copy or a disposable folder, never your only shared copy.

On iPhone, clear or cancel a few disposable downloads, check the VoiceOver result, and reopen Earshot to confirm the state. Try a malformed OPML file and listen for a useful explanation. If you use chapters, keep the chapter sheet open while switching episodes and confirm it shows the new episode's chapters. On Mac, check that Send Feedback describes the machine as a Mac. Tell us the build number, steps, and exact spoken status if something fails; please do not send private folder paths or file contents.

Kashe's story:

Kashe made a spare listening folder before her first visit of the day. Her phone had already written its place in an interview there. She opened the folder on her Mac, wrote from the Mac, then checked both files. The phone's place was still its own.

Renata called as Kashe was closing the laptop. “Did you get it working?”

“I checked what it kept,” Kashe said. “That's how I know.”

---

Chapter 107 - Build 300

What to try first:

On iPhone Duo with iOS 27.1 or later, open Earshot on the outer display, then unfold it. When the inner window has room, look for a sidebar with Inbox, Queue, Library, Downloads, and Settings. Choose a section, fold the phone, and check that the compact navigation keeps the same section. Start an episode before changing poses; check its playback position and Queue afterward. Try a narrow Split View window, VoiceOver, and large text. On a conventional iPhone, check that the familiar tabs still work. Tell us the pose, iOS version, screen, and exact spoken control if something moves or becomes hard to reach.

Kashe's story:

Renata handed Kashe an open Duo during lunch. Kashe moved through Earshot's sections with VoiceOver, chose Queue, and started an interview. She folded the phone while the host was mid-sentence.

The controls moved. The sentence kept going.

“Still in Queue?” Renata asked.

Kashe checked before answering. “Still here. Now let me hear the rest.”

---

Chapter 108 - Build 301

What to try first:

Open Earshot on iPhone Duo's inner display and move among Inbox, Queue, Library, Downloads, and Settings in the sidebar. With nothing playing, check that no empty mini-player frame takes space beside the navigation. Start an episode and check that the mini-player appears, stays reachable with VoiceOver, and keeps playing as you fold and unfold. Check the same section stays selected, then try a partially folded pose and a narrow Split View window. Try large text and tell us the pose, iOS version, screen, and exact spoken control if anything is missing or hard to reach. On a conventional iPhone, check that the familiar tabs and mini-player still work.

Kashe's story:

Kashe opened Inbox on Renata's Duo and noticed a quiet shape at the bottom of the screen. Nothing was playing, but the shape looked ready to be pressed. She traced its edge, then folded the phone. It was still there.

Renata made a note while Kashe checked the next build. The empty shape was gone. Kashe opened Queue, unfolded the phone, and found the sidebar where she expected it.

“Now there is room for the controls that matter,” she said.

---

Chapter 109 - Build 302

What to try first:

On iPhone Duo, start an episode and close the full player. Check that the mini-player's Play, skip-back, skip-forward, bookmark, and episode button remain reachable on the outer display, the open inner display, and during a fold. With VoiceOver, the episode button should speak the full episode and podcast names even when its visible title is shortened. Open the full player for the complete title and other controls. Then stop playback and check that the empty mini-player capsule disappears. Try large text, a partially folded pose, and Split View. Tell us the pose, iOS version, and exact spoken control if any action is missing or focus jumps. On a conventional iPhone, check the same mini-player actions.

Historical clarification (2026-11-08): Pausing keeps the mini-player visible. The empty capsule disappears after an episode finishes when nothing is queued next.

Kashe's story:

The interview title was longer than the space beside the controls. Kashe heard the whole name when she moved VoiceOver to the mini-player, then opened the full player to see what Renata was reading on the screen.

She folded the Duo. The controls stayed in reach. The name remained available when she asked for it.

“Keep the buttons,” she told Renata. “I can always open the title.”

Chapter 110 - Build 303

What to try first:

On an open iPhone Duo, check that Inbox, Queue, Library, Downloads, and Settings remain tabs. In Library, choose a show: its episodes should appear on the left and its description on the right. Choose an episode: its information and show notes should replace the right-hand detail without starting audio. Press Play in that detail or beside a list row: playback should start immediately. Use “Back to Library shows” to return to the show list. Check Inbox, Queue, and Downloads episode lists the same way. Fold the Duo, try a narrow Split View window, and try large accessibility text; details should remain reachable when the list takes the full width. With VoiceOver, check the list row, separate Play button, detail headings, and return control. Report any missing action or unexpected playback, including the pose and iOS version.

Kashe's story:

Renata opened the Library on the Duo. Kashe found the same five tabs she knew on her own phone, then chose a show from the list. Its episodes appeared beside the description. She opened one and read the notes without hearing it begin.

“Now Play,” she said. Renata pressed the button, and the player opened at once.

Kashe returned to the show list and tried another. The route back was where she expected it.

---

Chapter 111 - Build 304

What to try first:

If build 303 crashed on an iPhone running iOS 27.2 beta, update to this build in place from TestFlight. Keep your app data installed. Tap Open in TestFlight, then open Earshot again from its Home Screen icon. Check that your shows, Queue, and saved playback position are still there. Start an episode, move Earshot to the background, and return to it. If it crashes, please submit the report and tell us the build number, iOS version, and approximate time. On iPhone Duo, check that the familiar tabs and the lists beside their details still work after the update.

Kashe's story:

Kashe tapped Open after an update. The Home Screen came back. She tried the Earshot icon and landed there again.

She sent Renata the build number and the time it happened. Renata asked her to keep the app installed while they looked at the report.

The next build opened. Kashe checked her Queue first, then found the interview waiting at the same place.

“Good,” she said. “That was the part I didn't want to lose.”

---

Chapter 112 - Build 305

What to try first:

On an iPhone 17 with VoiceOver, open Inbox and flick right through several episodes. Each episode should be one stop rather than alternating between its title and a separate Play button. Double tap an episode to open its details without starting audio. From the episode row, use the Actions rotor and choose Play to start it immediately. Try the same sequence in Queue, Downloads, and a show's episode list in Library. If you have removed Play from Quick Actions, check that the row still offers Play in the rotor. With VoiceOver off, the visible Play button beside a row should still start audio immediately. On iPhone Duo, try the lists while folded and unfolded. Tell us the build, device, iOS version, list, and exact spoken sequence if an extra stop or missing action remains.

Kashe's story:

Kashe moved through her Inbox on the bus. VoiceOver said an episode title, then made her flick again just to pass a Play button before reaching the next title. The Queue did the same.

After updating, she heard one episode per flick. A double tap opened its notes; Play waited in the row's Actions rotor when she wanted to listen. Renata could still tap the visible Play button beside an episode without opening the notes first.

---

Chapter 113 - Build 306

Earshot now runs natively on iPad while keeping the five primary tabs. On a wide iPad, select an Inbox episode and read its information beside the list. In Library, choose a podcast, then an episode; use Back to Library shows to return. Try Search and Downloads in both portrait and landscape. Make the app window narrower and wider while reading an episode and while audio plays, then check that your place and playback stay intact.

In Settings, choose Open another Earshot window. Browse different tabs and episodes in each window, play an episode, close one window, and check that audio and the remaining window continue. This two-window sequence needs your physical iPad report because simulator automation cannot reliably identify both scenes.

With VoiceOver, check the list-to-detail reading order, selected episode, Play and Pause, and player controls. Try a hardware keyboard and pointer if available. On iPhone Duo, check folded and unfolded lists and playback; on a standard iPhone, check the usual single-column flow. Please include build 306, device, iOS version, window arrangement, and exact spoken sequence or control behavior in any report.

Archive note: The build 306 tester notes above are the recorded chapter; no separate Kashe story text appears in the repository history.


---

Chapter 114 - Build 307

Earshot 1.2.6 now includes an independent Apple Watch podcast player alongside the current iPhone Duo and native iPad experience. On Apple Watch, browse Library and Inbox, subscribe to feeds, stream directly, save episodes for offline playback, manage Queue and bookmarks, and use accessible Now Playing controls. When both devices are available, try iPhone Control and transfer playback in each direction. Earshot also offers watch complications, Smart Stack widgets, and playback shortcuts.

This is one integrated hardware evaluation. With VoiceOver enabled, follow the steps in the Earshot Apple Watch device-testing guide: first use the watch without the iPhone, then test offline playback, Bluetooth, background audio, handoff, synchronization and widgets. Please report the step number, device and OS versions, exact spoken text, what audio played, and which connections were available if anything differs from the expected result. The prior 1.2.6 Duo and iPad changes remain included; the iPad Library sidebar fix after build 306 is included as well.

Archive note: Build 309 reused this chapter with only its build number changed in the tester-note heading. No separate Kashe story text appears in the repository history.

---

Chapter 115 - Build 310

What to try first:

Start an episode on iPhone, then open Earshot on Apple Watch. Home should name the iPhone, podcast, episode, playback state and position. Open iPhone Control and pause, play, and skip the iPhone. Transfer to Apple Watch; the same episode should start near the same position and speed, and the iPhone should stop after confirmation. Then start an episode directly on the watch. On iPhone, open Settings > Apple Watch Playback and transfer it back. Repeat after pausing, seeking, closing an app, or taking the devices out of range. A stale session should say last reported; a failed control or transfer should say so and avoid two devices playing. With VoiceOver, note exact speech, focus, both devices' audio and positions, watchOS/iOS versions, and which connections were available.

Kashe's story:

Kashe left her phone in her work bag and opened Earshot on her watch. The interview she'd started in the car was missing. She could hear it from the phone, but the watch had no idea what was playing.

She told Renata, then tried the next build. This time the watch named the interview and said it was playing on iPhone. Kashe pressed Transfer and waited for the sound to move before putting the phone away.

“Tell me which one has it,” she said. “Then let me choose.”

---

Chapter 116 - Build 311

What to try first:

With VoiceOver, open Up Next on iPhone and Apple Watch. Add an episode on iPhone, then open Up Next on watch and choose Refresh Queue. Its title and podcast should appear even if it is not downloaded to the watch. Add another episode on watch, then refresh the iPhone queue; both should remain. Try a removal and reorder on each device, then separate the devices, make another queue change on each, reconnect and refresh. Removed episodes should stay removed and independent additions should survive. Transfer playback in both directions with a nonempty queue; if synchronization fails, the source should keep playing and the app should say so. Tell us the exact spoken status, episode titles, devices and OS versions, connection state and approximate time if a queue entry is missing or reappears.

Kashe's story:

Kashe lined up two interviews on her phone, then left it charging while she walked out with her watch. Up Next on her wrist was empty. She could still start a show, but the order she had chosen was gone.

In the next build she opened Up Next and heard the interviews in order. She added one more from the watch. When she returned to the phone, all three were there.

“That is the same queue,” she told Renata. “Now I can trust what plays next.”

---

Emergency chapters 117 and 118 shipped as the following plain test instructions while the watch-open crash was being isolated. Their exact TestFlight notes are preserved here.

---

Chapter 117 - Watch-open crash repair candidate

Please update Earshot from TestFlight without deleting the app. With the iPhone and Apple Watch nearby, open the watch app several times, including while Earshot on iPhone is open and while it is in the background. The iPhone should remain running. Open Up Next on both devices and refresh the queue; adding an episode on either device should appear on the other without a crash. If the iPhone closes, note the exact time, whether the phone app was foregrounded, and the build number. We will inspect the device crash report.

This build recompiles the paired queue validator implicated in the build 311 iPhone crash reports and rejects oversized queue responses before decoding. Build 311 was removed from public beta testing while the replacement is verified. Other watch features remain as in build 311. Physical paired-device and VoiceOver behavior still need confirmation.

---

Chapter 118 - Watch-open crash isolation

Builds 311 and 312 crashed the iPhone when the Apple Watch app opened. Please update Earshot in place, without deleting app data, then open the watch app several times with the iPhone app foregrounded and backgrounded. The iPhone should stay running. VoiceOver users should still be able to play on the watch, control iPhone playback, and transfer the current episode. Up Next remains available locally; its immediate paired-device refresh is temporarily disabled and should say that queue changes sync through iCloud when available. Queue changes may take longer to appear on the other device. If either app closes, note the time, device, and build number so we can inspect its crash report.

---

Chapter 119 - Keep the same place

What to try first:

Update Earshot to 1.2.6 (314) on iPhone and Apple Watch without deleting either app. Start an episode on iPhone and note the position and a recognizable sentence. Transfer to Apple Watch. The watch should continue near the phone's position when the phone stops, without repeating or skipping about 30 seconds. Try again at normal and 1.5 times speed, and tell us the two positions if they differ.

With VoiceOver on the watch, two-finger double tap the display on Home, Now Playing, and iPhone Control. It should play or pause the device that screen controls. The ordinary Play and Pause buttons should still work. On iPhone Control, an unavailable phone should report failure rather than claiming playback changed. Tell us the screen, what VoiceOver said, and whether audio changed once, twice, or not at all.

Kashe's story:

Kashe stopped an interview on her phone and started it on her watch. The speaker repeated a sentence she had heard before. She checked both positions. The numbers were close enough to look right at a glance, but the words were not.

Renata asked her to try again after the update. Kashe listened for the last word before she transferred, then for the first word on the watch. After that she tried the two-finger tap she used when she didn't want to hunt for a button.

“Same place, one action,” she said. “That's what I need.”

---

Chapter 120 - Build 315

What to try first:

This private 1.2.6 build brings the iPhone Duo, native iPad, and Apple Watch work together. Update in place on iPhone and watch without deleting your library. With VoiceOver on, open Earshot on the watch several times while the phone app is open and in the background. The phone should stay open and your Queue and saved place should remain.

Start an episode on iPhone. Note the time and a recognizable sentence, then transfer to Apple Watch. The watch should continue close to the phone's final position, without repeating or skipping about 30 seconds. Repeat at normal and 1.5 times speed, and transfer back to iPhone. On Watch Home, Now Playing, and iPhone Control, try VoiceOver's two-finger double tap. Each gesture should play or pause the device that screen controls once. Report the screen, exact spoken words, both positions, and what audio changed.

Try a watch download and playback away from the phone, then reconnect and check progress and Queue on both devices. Immediate paired Queue refresh remains disabled after the earlier phone crash; Queue changes should sync through iCloud when available and may take longer. On iPad, move between Library and podcast details with VoiceOver, select an episode before pressing Play, and check that focus and playback stay predictable. On iPhone Duo, fold and unfold while browsing and playing. Please include device and OS versions, build number, exact speech, and connection state with any problem.

Kashe's story:

Kashe put her phone down and opened Earshot on her watch. The phone stayed open. She found the interview where she left it, listened to the end of a sentence, and moved it to her wrist. This time she waited for the next words instead of watching the clock.

At lunch, Renata handed her the iPad. Kashe moved from her Library to the show beside it, chose an episode, and waited. Silence, until she pressed Play. She smiled at that. Choice should sound like choice.

Later, with both hands full, she used the two-finger tap on her watch. The interview paused once. “There,” she said. “Now let me see if it keeps doing that tomorrow.”

---

Chapter 121 - Keep the transfer open

What to try first:

Update Earshot to 1.2.6 (316) on both iPhone and Apple Watch without deleting either app or your library. In iPhone TestFlight, check that the companion Watch app finishes updating and says Open.

Start an episode on iPhone and note its position and a recognizable sentence. On Apple Watch, open Earshot, choose iPhone Control, then Transfer to Apple Watch. The Watch app should stay open, begin the same episode near the phone's final position, and ask the phone to stop only after Watch audio starts. Repeat three times at normal speed and at 1.5 times speed, including with Earshot on iPhone in the background. If the Watch returns to its face, note the exact time and send the newest EarshotWatch crash report. Tell us the last words heard on iPhone, the first words heard on Watch, both positions, and whether one or both devices played.

With VoiceOver, try the two-finger double tap on Watch Home, Now Playing, and iPhone Control. Each screen should play or pause the device it controls once. This build repairs the transfer crash path; moving an episode while the phone is paused still requires starting phone playback first. Immediate paired Queue refresh remains disabled after the earlier iPhone crash, while Queue changes can sync through iCloud when available.

Kashe's story:

Kashe had heard the interview stop when Earshot vanished from her watch. Her phone kept talking, but the next sentence never reached her wrist. She saved the time, updated both apps, and asked Renata to listen beside her.

"Let's hear where it lands," Kashe said. She noted the last words from the phone, touched Transfer on the watch, and waited for the first words there. A button could say the transfer worked. The next sentence would tell her whether it really had.

---

Chapter 122 - The place she kept

What to try first:

Update Earshot to 1.2.6 (317) on iPhone and Apple Watch without deleting either app. Confirm the Watch companion says Open in iPhone TestFlight. With VoiceOver, start an episode on Watch, pause it with a two-finger double tap, then try the same gesture on Home, Library, Up Next, Inbox, Downloads, an episode detail, Settings, and Now Playing. Each tap should change Watch playback once, including after navigating away. In Now Playing, choose Apple Watch controls or iPhone controls and check that the spoken device and buttons match the chosen section. Tell us the screen, exact speech, and which device changed.

Pause an iPhone episode at a recognizable sentence, including at the beginning, then choose Continue saved episode on Apple Watch. The phone should remain paused. Next, make the phone unavailable and try the saved episode on Watch over Wi-Fi, then with a completed Watch download while offline. The saved position may be behind the phone's last unheard changes; the Watch should say when the current phone state is unverified. If media cannot be streamed or is no longer available, report that message and whether a download existed.

While iPhone is actively playing, use Transfer to Apple Watch and then transfer back. Repeat at normal and 1.5 times speed with the phone app both open and in the background. The Watch should stay open, reach the same sentence, and avoid playing both devices after confirmation. Include both positions, the last and first words heard, connection state, and any crash time. Immediate paired Queue refresh remains disabled; Queue changes can sync through iCloud when available.

Kashe's story:

Kashe paused the interview on her watch and slipped her hand into her coat pocket. Outside, she tapped twice again. The voice returned to her wrist, even though her phone was still nearby. She tried it from the Library, then from the Queue. The same voice came back each time.

Later, Renata paused the interview on the phone just as a new speaker began. Kashe chose to continue on her watch. The phone stayed quiet. When they walked beyond its reach, the watch held the last place it had heard about. “Tell me when that place is old,” Kashe said. “I can find the next sentence.”

---

Chapter 123 - One place to listen

What to try first:

Update Earshot to the proposed internal 1.2.6 (318) on iPhone and Apple Watch without deleting either app. On Watch Home, find the single Now Playing summary. With VoiceOver, check that it speaks the episode, podcast, playing or paused state, device, and position. Open it, return to Home, and check that focus returns to Now Playing. Confirm Library, Up Next, Inbox, Downloads, Bookmarks, and Settings remain reachable.

Start an episode on Apple Watch. In Now Playing, try Play or Pause, skip backward and forward, restart, and adjust the playback position. Open Playback speed, Chapters when the episode has them, and Sleep timer. Check that each choice remains reachable and its selected state or result is spoken; return from each screen and check focus returns to its link. Try VoiceOver's two-finger double tap while playing, paused, and buffering on Home, Now Playing, and each secondary screen. It should act once on the established playback target.

Open iPhone controls and Apple Watch controls without pressing Transfer. Merely viewing either set must not start audio, stop the other device, or move playback. While iPhone is playing, try its controls, then use Transfer to Apple Watch and wait for confirmation. Transfer back to iPhone. Note the last and first words heard, both positions, and whether either device kept playing unexpectedly. Repeat with the phone app in the background and with a brief connection interruption; a failed or uncertain transfer must say so without claiming success or closing either app.

Pause an iPhone episode at the beginning and again later. Check that Continue saved episode on Apple Watch uses the latest saved place and leaves iPhone paused. Try with iPhone unreachable and an already downloaded Watch episode. The Watch should identify an unverified iPhone position and must not promise media it cannot access. Report the exact spoken message, position, device, connection state, and any focus jump or crash time. Immediate paired Queue refresh remains disabled; Queue changes can sync through iCloud when available.

Kashe's story:

Kashe opened the watch before leaving the house. Three places had offered to take her back to the same interview. This morning there was one. It told her what she was listening to, where it was playing, and how far she had gone.

She opened the controls, changed the speed, and returned to the same spot in the list. Later she looked at the phone's controls while the interview played on her watch. Nothing moved until she chose Transfer. She waited for the answer before she put the phone away.

“Show me where I am,” she told Renata. “Let me decide when to move.”

---

Chapter 124 - The page that stayed

What to try first:

Update Earshot to internal 1.2.6 (320) in place, without deleting the app or your library. Open a podcast with a long episode history. In its episode list, use Show 100 more until Load 10 older episodes appears. Note an episode near the bottom, then load older episodes. The expanded list should remain available instead of returning to its first 100 rows. With VoiceOver, check that focus stays on the Load control if you waited there, or on the episode you moved to while the request ran. Try both chronological orders. If a podcast exposes no older history, use another long-running show. Tell us the episode and where focus or the visible list landed if it jumps.

Across the podcast list, Downloads, folder runs, app icon badge setting, and Shortcuts, check that episode status says Played or Unplayed consistently. Unplayed still includes an episode you started but have not marked played. On an episode row or Now Playing, audio without a completed download should say “Not downloaded. Plays using an internet connection.” when it has an online source. A failed download with an online source should say “Download failed. Plays using an internet connection.” If no online source is available, it must not promise streaming. Test with and without a connection, and tell us the exact words you hear.

The Watch playback and simpler Now Playing layout from build 318 remain in this candidate. As a quick regression check, start playback directly on Watch and use VoiceOver's two-finger double tap to pause and resume it. On iPad, open a podcast from Library and switch back; on iPhone Duo, browse and return to the same episode. Report any changed playback target, lost place, crash, or unexpected focus move with the device, OS, and build number.

Kashe's story:

Kashe was working backward through an old language series. She opened another hundred episodes, found the one she wanted, and asked for ten more from the publisher. The list used to fold back under her finger. This time the episode stayed where she could find it.

Renata asked whether it had been played. “Partly,” Kashe said. “I haven't marked it played yet.” The list called it Unplayed, just as the action did. On another row, Earshot told her the audio was not downloaded and needed the internet. She saved that one before leaving the house.

---

Chapter 125 - The list that stayed open

What to try first:

Update Earshot to internal 1.2.6 (321) on iPhone and Apple Watch without deleting either app or your library. On iPhone, open Settings, then Apple Watch Downloads. With VoiceOver, find your followed podcasts, go Back, and open Apple Watch Downloads again. The iPhone should stay open both times. Choose a podcast and an episode, then activate “Download [episode title] on Apple Watch.” If the request is queued, check Downloads on Watch for progress. If the Watch is not ready, Earshot should say the episode was not queued. If the iPhone closes, send the time, the last control you activated, your device and OS, and the newest Earshot crash report.

On iPhone, replay an episode already marked Played, especially one you had reached near its end. Confirm that audio starts and does not immediately stop. Pause and resume, then try marking it Unplayed and playing again. Try a different episode with a saved position away from the beginning; that position should remain available. If playback is silent, stops, or crashes, send the episode title, position, actions, device, OS and build number.

On a wide iPad running iPadOS 26.0, find “Search your library” in the navigation drawer. Search for a podcast, open a result, go Back, edit the query, and open another result. Check that Search stays reachable with VoiceOver and that switching results does not close Earshot. The same Search path passed simulator checks on iPadOS 26.5 and 27.2; physical VoiceOver focus and window-resize behavior still need your assessment. Watch playback handoff remains a separate open test and is not claimed fixed by this build.

Kashe's story:

Kashe opened the Apple Watch Downloads list on her phone to save an interview for a walk. Before, Earshot had vanished as soon as she entered. This time she found the show, returned to Settings, and opened the list again. It stayed long enough for her to choose the episode and hear whether the Watch accepted the request.

Later she revisited an interview she had already finished. The old ending no longer pulled her straight to silence. She heard the beginning, paused at a sentence she wanted to keep, and knew where to return.

---

Chapter 126 - Where the episode waits

What to try first:

Update Earshot to internal 1.2.6 (322) on iPhone without deleting the app or your library. In Library, open a podcast with episodes in Inbox and Queue. With VoiceOver, move through its episode rows. Each row should remain one stop and say one placement before the title: “Now Playing” for the loaded episode, even when paused; otherwise “In Queue” or “In Inbox” where applicable. Played and download information should still follow the title. The same short words appear beside the episode visually.

From that podcast, add an Inbox episode to the end of Queue. Hear the existing confirmation, then check that its row changes to “In Queue” without jumping away. Remove it from Queue and check the row again. Try a finished episode kept in Queue, an excluded or dismissed Inbox episode, and the Select episodes mode. On a long show, load more episodes, scroll, return, and check that the status and VoiceOver position remain sensible. Send the episode, exact words, actions, device, OS and build number if a badge is wrong, focus moves unexpectedly, or the list slows down.

This build also restores StoreKit suites in automated CI and keeps feed-parser and background-refresh error details out of public diagnostics. These changes do not alter purchases or listening data. Apple Watch handoff and Paul's reported Watch reachability still need separate physical testing; this build does not claim to resolve them.

Kashe's story:

Kashe was choosing the next interview from a long show. She added one episode to Queue, then returned to the show. The row now said “In Queue” before its title. Another still waited in Inbox. She paused the interview already loaded in the player; its row kept saying “Now Playing,” so she knew which one would resume.

Renata asked whether the badges made the list longer to hear. Kashe moved to the next row. One stop, one place, then the familiar played and download details. She could decide what to hear next without opening each episode to find where it had gone.

---

Chapter 127 - A place found in Search

What to try first:

Update Earshot to internal 1.2.6 (323) in place, without deleting the app or your library. This build supersedes internal 322. In Library, use Search your library to find an episode that is in Inbox and another you added to Queue. Each local episode result should be one VoiceOver stop and say one status before its title: “Now Playing” for the loaded episode, including when paused; otherwise “Queued” or “In Inbox.” Open a podcast from Search and check the same status in its episode list. Add Podcast's directory search is unchanged.

In Settings, open Quick Actions. The Episode and Queue choices that configure download actions should say “Download / Remove Download” in both Enabled and Available lists. Add or remove that choice and listen to the confirmation. On an actual episode, the action should still say “Download” when audio is absent or “Remove download” when it is saved. This changes the setting's name, not the download behavior or your saved choices.

Check the Library episode rows from Chapter 126 as well: move an episode between Inbox and Queue, try a paused Now Playing episode, and return to Search. If a status is stale, a row becomes two VoiceOver stops, the search field or focus moves unexpectedly, or an action has the wrong name, send the exact words, episode, actions, device, OS and build number. Watch handoff and Paul's Watch reachability remain separate open tests; this build does not claim to resolve them.

In Settings > Playback, turn on Keep finished episodes in Queue. For a podcast with auto-queue and a count cap, finish an episode, then refresh after a newer one arrives. Eviction should leave it Played, not Unplayed. Catalog Queue removal also keeps Played. Past reversals are not guessed back; mark those Played once. Send the title, show and steps if one returns.

Kashe's story:

Kashe remembered part of an interview title but not where she had put it. She searched her library and found the episode marked “Queued.” The next result still said “In Inbox.” She opened the show, paused the episode already loaded, and heard “Now Playing” when she found it again.

Renata then showed her the Download choice in Quick Actions settings. Its longer name explained that the same choice could add or remove a saved file. When Kashe returned to an episode, the action still named the one thing it would do right then.

---

Chapter 128 - The thread she kept

What to try first:

1. Update Earshot to 1.2.6 (324) in place on iPhone, iPad and Apple Watch. Do not delete the app or your library. This build combines the previous Watch, iPad, Queue, Search and playback fixes with the new Partially Played filter.
2. In Library, open a podcast with an unfinished episode saved above zero, one at the beginning, and one completed. Choose Partially Played. VoiceOver should say “Showing N partially played episodes.” Only unfinished episodes with a saved position above zero should appear. Change sort order, search within the podcast, and load older episodes; check the count and browsing position.
3. While focused on a matching episode, finish it or mark it Played. The row should leave the filter without trapping VoiceOver focus. Return after a sync or navigation change and check that the count and row state agree. Episode actions should remain in their usual rotor order.
4. On iPhone, use the largest accessibility text size, rotate to landscape, and open Now Playing. Check that Play or Pause, skip, position and secondary controls remain reachable. In Settings, choose the playback-position adjustment “5 minutes,” leave, then return to confirm it stayed selected.
5. On Watch, repeat the previously working two-finger double tap to pause and resume, and start Watch playback without first playing on iPhone. Separately test handoff in both directions while playing and paused: note the last and first words, positions, confirmations and whether both devices play. Try an unreachable phone and an already downloaded Watch episode offline. Handoff, stale-state focus and offline combinations still need your acceptance; an offline Watch cannot fetch unseen phone changes or missing audio.
6. On iPad, Search your library for two podcasts, open one, return to edit the query, then open the other. Check spoken order, focus and that choosing a result does not start audio. Send the episode, device, OS, build number and exact spoken words for a mismatch or crash.

Kashe's story:

Kashe stopped an interview halfway through before visiting a client. Later, she opened the show and chose Partially Played. The interview was there, with the place she had saved. A finished episode was absent. That made the list shorter without making her remember another title.

Renata asked if she had found what she wanted. “I found where I left off,” Kashe said. She checked the position once, then pressed Play.

---

Chapter 129 - The episode she could keep

Build 325 was prepared but not distributed; Chapter 130 is its replacement TestFlight candidate.

What to try first:

1. Update Earshot to internal 1.2.6 (325) in place on iPhone and any second signed-in iPhone or iPad. Do not delete the app or your library. This build recovers missing local feed episodes and protects Played and Unplayed changes during cloud sync. It retains build 324’s Watch, iPad, Search, Queue and Partially Played work.
2. On iPhone, play an episode until about one to three minutes remain, then mark it Played. Leave the podcast, reopen it, quit and reopen Earshot, and check Library’s Unplayed and Partially Played filters. The episode should stay Played and should not reappear there. Note the title, saved position and exact steps if it returns.
3. Mark a different episode with a saved position Unplayed. Check that its listening place remains. Let a second signed-in device sync, if available, and check both episodes again. Do not reset your library to create a test case.
4. On two signed-in devices, refresh a podcast whose newest episode appeared on one device but was missing on the other. Refresh the second device again after sync. The locally missing episode should appear without duplicate rows. Check that previously Played, dismissed, downloaded and queued episodes retain their state. Ordinary refresh should not automatically add recovered old rows to Inbox, Queue or Downloads.
5. In a Library folder run, try Pause, Resume and Stop after current. Check the next episode and ordinary Queue. Report any audio failure with device, OS and last spoken episode. Four folder-run cases fail on the iOS 27.2 simulator on both build 324 and this source; the iOS 26.5 suite passed. Physical playback still needs checking.
6. Recheck Watch’s two-finger double tap and independent Watch playback. On iPad, Search your library, open a result, return and edit the query. Watch handoff, offline/stale state and VoiceOver focus still need separate acceptance. This build does not claim to fix Paul’s Watch contact or the anonymous Inbox and iPad selection reports.

Kashe’s story:

Kashe marked an Archers episode Played before its last few minutes. Later, it was still Played, and her saved place on another episode remained. On her second device, a missing new episode appeared after refresh. She could choose what to hear next without retracing a finished story.

Chapter 130 - The next episode, once

What to try first:

1. Update Earshot to TestFlight 1.2.6 (326) in place. Do not delete the app or reset your library. This build replaces the held 325 candidate; it includes its feed-refresh and Played-state fixes plus a Folder Run pause and completion fix. It retains build 324's Watch, iPad, Search, Queue and Partially Played work.
2. On iPhone, play an episode until one to three minutes remain, then mark it Played. Leave and reopen the podcast, quit and reopen Earshot, and check Library's Unplayed and Partially Played filters. It should stay Played. Mark a different episode with a saved position Unplayed; its listening place should remain after sync.
3. If you have a second signed-in iPhone or iPad, refresh a podcast with a newer episode present on one device but missing on the other. Refresh again after sync. The missing row should appear once. Check that Played, dismissed, downloaded and queued episodes keep their state; recovered old rows should not be automatically added to Inbox, Queue or Downloads.
4. Start a Library folder run. Near the end of an episode, Pause and quickly Resume, then let it finish; the next episode should be selected once. Try Pause, Resume, Stop after current, Cancel, and starting an unrelated episode. Check the next episode and your ordinary Queue. Report the last spoken title, device, OS and exact steps if audio or progression fails. Four folder-run cases failed on the original iOS 27.2 simulator; this source passes on a second. Physical playback still needs checking.
5. Recheck Watch's two-finger double tap and starting playback on Watch without first playing on iPhone. On iPad, use Search your library, open a result, return, and edit the query. Watch handoff, offline and stale-state cases still need separate testing. This build does not claim to resolve Paul's Watch contact or the anonymous Inbox and iPad selection reports.

Kashe's story:

Kashe paused an episode as she reached the door. When she returned, the folder run moved to the next story only once. An Archers episode she had marked Played stayed that way, and the newer episode on her other device appeared after refresh. She did not have to rebuild her place in the queue.

---

Chapter 131 - The row that still belonged

What to try first:

1. Update Earshot to internal 1.2.6 (327) in place. Do not delete the app or reset your library. It retains build 326's work and adds folder navigation, clearer onboarding and safer Inbox selection.
2. In Library, Folders, open a folder and double tap a podcast row. It should open that podcast's episodes. Go Back and check that VoiceOver returns sensibly to the folder row. Its Actions rotor should still offer “Remove from folder.” In Select mode, activating the row should select it instead of opening it.
3. If you have a separate fresh test installation, visit all ten onboarding pages with Back and Next. Each heading should say its title and page number. On “Add your first podcast,” Next stays dimmed until you follow a podcast; after that, “Start Listening” should work on the last page. Do not erase your real library to test this. Existing users can open Settings, Help & About, “Inbox, Queue, and Downloads guide.” Check that the guide opens without a connection and remains readable at the largest text size.
4. In Settings, Quick Actions, check the explanation. In a podcast episode list and Queue, double tap should open details; enabled episode actions belong in VoiceOver's Actions rotor. The configured download choice is “Download / Remove Download,” while an episode's action names its actual state.
5. On iPad, open Inbox, choose “Select,” and activate one episode. It should announce selected and offer “Mark 1 episode as played.” Mark it Played; it should leave Inbox. Separately, remove a selected row or change its podcast's Inbox inclusion or folder membership before using a batch action. The count and focus should recover; an episode that left the chosen scope must not be marked Played by the stale action. Try both a sole row and one among several.
6. Check two-device Inbox differences and Folder Run playback separately. Historical dismissals are not restored. Send the episode, device, OS, steps and spoken words for a wrong row, action, focus target or listening state. No new Watch handoff claim is made here.

Kashe's story:

Kashe opened a show from its folder, then returned to the same row. Later, she selected an Inbox episode just as the show left that scope. The old selection could not silently mark it Played. She checked the list and chose her next episode on purpose.

---

Chapter 132 - The place she can name

What to try first:

1. Update in place to internal Earshot 1.3.0 (328); do not delete the app, reset your library or remove downloads. Build 327's work remains. Immediate paired Watch Queue snapshots stay disabled.
2. In Settings > Quick Actions > Episode actions, find “Mark as Played / Unplayed” in Enabled or Available. Enable it if needed. In Library > podcast > Filter episodes > All, focus a played episode and choose “Mark as unplayed” in VoiceOver's Actions rotor. Double tap still opens details. For several episodes, use Select episodes and confirm the counted action. Help & About explains both routes.
3. On two devices in the same iCloud account, find a recent episode present on one but missing on the other. Refresh that podcast on the second device; check for one row, its Played state and saved position, then reopen the app. If Inboxes differ, report the episode and each device's Inbox inclusion, count and age settings. “Last completed on this device” does not mean the other device has every episode.
4. Mark an episode Played with one to three minutes left. After sync, check Unplayed and Partially Played on both devices; it should stay Played. Starting an episode from a list deliberately puts it in Queue. If a partially heard episode leaves Inbox, check Queue and Partially Played for its saved place. Report lost progress separately; do not reset history.
5. While Inbox is open on one device, change a podcast's Inbox inclusion on the other. After sync, the list and selection should update; a row that left the scope must not be marked Played. Report exact steps and spoken words if not.
6. Watch Queue uses iCloud; “Refresh Queue” should say immediate paired refresh is unavailable. Local Queue and playback remain usable. Check eventual arrival only while connected. Previously accepted Watch playback and folder/guide checks need no routine repeat. Fresh-install onboarding and prompt Watch Queue sync remain unverified.

Several public playback, Queue and discovery diagnostics now omit private titles and free-form errors. The broader audit remains open; no real leak was established.

Kashe's story:

Kashe found an interview she had finished. The setting named both directions; the episode offered “Mark as unplayed.” On her other device, she knew which row to look for and kept the place she had saved.

---

Chapter 133 - Room to return

What to try first:

1. Update Earshot in place to internal 1.3.1 (344). With VoiceOver and Podcast description set to Brief, open Discover > Fiction > Top Fiction shows, load 25 more results, and open a show whose button says “Follow.” Try Back immediately, then reopen the same show, wait for its episodes, flick through a few, and try Back again. Report whether either tap or flick stalls and the show title.
2. In an unfollowed show with many episodes, the preview should first say how many of the total are shown. Find “Load 50 more episodes,” activate it, and check that the next episodes become available and Back still responds. Try the oldest-to-newest sort and search for an older episode; search should cover the full feed, including episodes beyond the first page. The existing episode Play and Queue actions should retain their names and order.
3. Repeat the preview entry with Podcast description Off if Brief still feels slow. Note whether sluggishness begins before the feed finishes, when the first rows appear, or after Load More. This build reduces preview row work measured in a simulator; physical VoiceOver speech and focus responsiveness still need your check. Do not delete the app or reset your library.

Kashe's story:

Kashe opened a long-running show from Fiction. Its first episodes appeared without making her wait for the whole archive to become a list. She went back, returned to the show, and asked for more episodes when she was ready. The place she had come from was still close at hand.

---

Chapter 134 - The last word, build 347

What to try first

1. Update Earshot in place to 1.3.2 (347). Keep your library and downloads. With VoiceOver on and Larger Text at its largest setting, open a podcast you follow in Library. Pick one with a long description. From the description, flick right past “Read full description” and the episode controls. Can you reach the first two episodes without a three-finger swipe?

2. In Library, open Discover Podcasts, then Browse Categories. Open a chart and pick a show you don’t follow. Try the same right flicks. If you hear “vertical scroll bar,” please tell us which screen you were on and what VoiceOver said just before it.

3. Long descriptions now show a three-line preview at accessibility text sizes. VoiceOver should still read the whole description in one stop. Try “Read full description,” then Done. Where does focus land? If you use the mini-player, check that flicking left from it still takes you back into Discover. Please put your text size back where you like it afterward.

Kashe’s story

“Did you listen to the one about the ferry?” Renata asked.

“I’m getting there.”

“It’s eleven minutes.”

“I know. I’ve been reading about the boat.”

The last line of the description said the ferry captain’s daughter still had the bell. Kashe had a minute before her next visit. She flicked past the description, found the first episode and pressed Play.

Two sharp rings. Then a woman said, “Dad used to do that to get us in for supper.”

Kashe paused it and sent Renata a message.

“You left out the best part.”

“You’ve heard six seconds.”

“Seven.”

---

Chapter 135 - The short list, build 348

What to try first

Update Earshot in place to 1.3.2 (348).

1. Choose podcasts before importing. In Library, open Discover Podcasts, then Import OPML file. Pick a file. You should start with zero selected and Import disabled. Try Select All, then Deselect All. Select one show, search for another and try Select Matching. Clear the search. Did the first show stay selected?

Try Cancel first. Nothing should be added. Open the file again, choose a few shows and use the Import button with the count. Check that only those shows and their folders were added. If you use VoiceOver, can you tell which rows are selected?

2. Review a feed address. Use a public show you don’t mind removing. Please leave private feeds out of this test. In its podcast settings, choose Find New Address. Check a public replacement or choose Keep Old Address. A suggestion needs your approval. If you approve one, refresh the show, check its folder and saved place, then use Find New Address, Undo address update, Restore address. Automatic searches are off by default. You can turn them on in Settings, Feed Refresh. Unavailable shows awaiting a decision appear under Needs Review in Library.

3. Check where focus returns. With VoiceOver on and Larger Text at its largest setting, open a followed show with a long description. Choose Read full description, then Done. You should be back on Read full description. Flick right to the episode controls and the first two episodes. Try it again on a show in Discover Podcasts, Browse Categories, then a chart. Please tell us what you hear when the description closes.

Kashe’s story

Renata sent over the list she’d promised.

“You said you’d send me a couple of shows.”

“There are a couple in there you’ll like.”

Kashe opened the file. Eighty-three.

She typed ferry into the search field and picked two. Then she looked for the show Renata had mentioned about a woman who repaired pianos out of the back of a van.

The button said “Import 3.”

She was halfway through tying her shoe when she thought of something. She went back and searched for piano again.

“Renata, how many shows do you listen to about tuning pianos?”

“Four.”

“You don’t have a piano.”

“Neither does the woman in the van.”

---

Chapter 136 - The second knock, build 349

What to try first

Update Earshot in place to 1.3.2 (349). Keep your library and iCloud settings as they are. This build reduces work when Earshot checks your Queue and refreshes shows. We’d like to know how VoiceOver feels on your phone.

1. With VoiceOver on, open Queue when the library isn’t refreshing. Notice the first few episodes and your place in one you’ve started. Flick right through several rows, then left through the same ones. Does each flick get a prompt response?

2. In Library, double-tap Refresh library. Go straight back to Queue. Repeat those flicks while it’s refreshing and again just after it finishes. If it finishes quickly, tell us that too. Try moving through Library as well. Do the words come one at a time or all at once after a pause?

3. Check the order of the episodes you started with and your saved place. If you already use Earshot on a second device, compare after it syncs. No need to rearrange, remove or mark anything played.

4. For comparison, go to Library, Discover podcasts, Browse categories, Fiction, Top Fiction shows. Notice the wait for the first shows separately from the next flick. If available, double-tap Load 25 more results, then flick left into the added shows. Switch to another app and back, then flick right. How quickly does it respond? This build has no Discover-specific change.

If you hit a pause, please tell us the screen, the last thing VoiceOver said, what you tried next and roughly how long it took. Did focus move somewhere unexpected? Was a refresh running?

Kashe’s story

The piano tuner knocked twice.

Kashe took out an earbud and opened the door.

Nobody.

She put the earbud back in.

“Now listen to what happens when I put my hand on the lid.”

Two more knocks.

Kashe backed up fifteen seconds. Same two knocks, same distance down the hall.

She sent Renata the episode and the time to start it.

A minute later her phone rang.

“Did you get up?” Kashe asked.

“I went downstairs.”

---

Chapter 137 - One more stop, build 350

What to try first

This internal build is for checking Inbox responsiveness during a library refresh. If you’re still on 349, try these steps there first. Then update in place to 1.3.2 (350). Keep your library, filters and iCloud settings as they are.

1. With VoiceOver on, open Inbox when no refresh is running. Note the Inbox count, the first few episodes in Queue and your playback position. Flick right through several Inbox rows and back again.

2. In Library, double-tap Refresh library. Go straight to Inbox. On a large library, keep flicking right and left as new episodes arrive. Try the same rows again just after the refresh finishes. Does each flick speak promptly? Do you hear a pause followed by several items at once?

3. Check the Inbox count against the new arrivals for your current filter. Check it again after leaving Inbox and coming back. Shows you already have set to auto-queue should still add episodes as usual. The order of the episodes already in Queue should stay the same. Playing audio should continue and paused audio should stay paused at the same place.

If you notice a delay, please tell us the build, roughly how long it lasted, whether new episodes arrived and what VoiceOver said before and after. If the refresh finished before you got to Inbox, that’s useful to know too.

Kashe’s story

At the end of the ferry interview the man said he had one more stop to make.

Kashe heard a gate swing open, a dog bark twice and a very small voice say, “You’re late.”

Then the credits started.

She sent Renata a message.

“Who was waiting for him?”

“His granddaughter. There’s another episode.”

Kashe found it in her Inbox. Forty-eight minutes.

She had nine before her next visit.

She put the phone in her pocket and got out of the car.

Eight minutes later she took it back out.

Just the first minute.

---

Chapter 138 - The first minute, build 351

What to try first

Update in place to Earshot 1.3.2 (351). Keep your library and iCloud settings as they are. This build includes the Inbox speed change from 350 and three stability fixes.

1. Open Inbox with VoiceOver on. Flick through a few episodes and back. In Library, double-tap Refresh library and try Inbox again as episodes arrive. Check the order in Queue and your saved playback position afterward.

2. If you have two shows with the same name, try moving forward and backward by heading in Queue grouped by podcast. Do you land on both shows in both directions? In Library, open a show and listen to an unplayed episode with a known length. Compare that same row in Queue. Tell us which screen you used, your iOS version and exactly what VoiceOver spoke.

3. The fixes cover unfollowing during a feed check, keeping audio when a removal can’t be saved, and avoiding guesses when two episodes could match during feed repair. If you use these features, please check that your saved place, bookmarks and downloads still belong to the right episode. No need to unfollow a favorite, delete a download or move a feed to test this.

Kashe’s story

The little girl had a clipboard.

Kashe knew because every few seconds she could hear the clip snap shut.

“How many people were on the ferry today?” the interviewer asked.

“Twenty-three.”

“Your granddad told me twenty-two.”

“He never counts himself.”

The clip snapped again.

Kashe paused the episode and went inside for her next visit.

When she came back out, Renata had left a message.

“How far did you get?”

Kashe checked.

“Fifty-eight seconds.”

“Are you feeling all right?”

---

What to try first

Earshot 1.3.2 (352), internal testing

1. In Queue, group by podcast. With VoiceOver’s Headings rotor, move forward through two shows with the same name, then backward. Does it stop on both each way?

2. Filter Queue and select an episode. Open Discover, browse Top Fiction, load more and open the first new show. Go Back twice. Did you land on that show in the results, then on Discover in Queue? Check your filter, selection and scroll position.

3. At larger text sizes, open a show in Library. Can you read the full title below the toolbar? Scroll slowly through episodes and Settings. Check the text near the top and bottom bars in light and dark mode.

4. With spoken duration on, listen to the same unplayed episode with a known length in Library, Queue and episode details. Try the Play button separately. What does VoiceOver actually say?

Please include your iOS version, text size and the screen you were on if something goes wrong.

Thanks to Colby for suggesting direct access to Discover. You can open it from Inbox, Queue, Library and Downloads.

We improved contrast and how episode text wraps. The automated audit still reports 39 occurrences across light and dark mode. Some labels looked complete at the sizes we tried. I want to know what happens on your phone.

Chapter 139 - The return trip, build 352

Kashe went back two seconds.

She’d heard something just before the clip snapped. A second voice, farther from the microphone.

“Do I count again?”

The little girl said, “Did you get off?”

“Yes.”

“Did you get back on?”

“Yes.”

“Well, there you go.”

Kashe sent Renata a message.

“She’s counting trips.”

“Have you made it past a minute yet?”

Kashe checked. A minute and eleven seconds.

She put the phone down and got her coat. Then she picked it up again.

“Does it count if I listened to part of it twice?”

Renata sent back a single word.

“Twenty-four.”

---

What to try first

Earshot 1.3.2 (359)

This build reduces repeated work during feed refresh and lets Earshot clean up downloaded audio after the player unloads it. Please retest these reports with VoiceOver.

1. Start in Inbox. If you have a Refresh Inbox action, use it and tell us where you found it. Otherwise open Library and choose Refresh library. Let it finish. Repeat, switching immediately to Settings this time. Swipe forward and back. Compare with Settings while idle. If speech pauses, tell us the last control, how long it paused and whether focus kept moving.

2. With spoken duration on, find the same unplayed episode in Library and Queue. Try Talking Scripture or Meridian Magazine if you follow them. Do you hear the length before the notes in both lists? Please include the episode and the exact words you heard.

3. In Queue grouped by podcast, start one heading before two shows with the same name. Set the rotor to Headings. Swipe down twice, then immediately up once. Did you land on the first matching heading or skip both? Swipe right to identify the episode. Try again from farther down the list.

4. With Keep finished episodes in Queue off and Delete downloads when done on, skip through the end of a downloaded episode. Does it leave Queue and does the download clear? Tell us which button or gesture you used and whether playback was paused.

5. In Settings, Playback, check the new help for Chapter navigation buttons. With the buttons hidden, can you find both chapter actions on Episode artwork in Now Playing for an episode with chapters?

Chapter 140 - The other column, build 359

At a minute and twelve seconds the interviewer asked, “What’s that other column for?”

“Dogs.”

There was a pause.

“Do they count twice too?”

“Depends.”

“On what?”

“Sometimes they swim back.”

Kashe pulled her coat off again.

Renata called just as she was winding the episode back.

“Where are you?”

“Still at the house.”

“I meant in the podcast.”

“I know.”

---

What to try first

Earshot 1.3.2 (360)

Please try these with VoiceOver. If something goes wrong, tell us the show, episode and last control you used.

1. While playing, change Playback speed in Podcast settings. The speed should change right away without losing your place. Pause, change it again and check that it stays paused. Resume and listen for the new speed.

2. Turn off “Ask where to file newly followed podcasts.” Follow a show from Browse or Search. Did a folder picker appear, did playback change or did focus move away from the show?

3. In Podcast settings, open Manage folders. Choose a parent and create a subfolder. Check the full path VoiceOver reads, then reopen the picker to check where it landed.

4. Set one show to automatically download new episodes and another to stream. Turn off automatic Queue downloads for this check. After both publish, refresh Library and check Downloads before pressing Play. Which show started downloading?

5. With Keep finished episodes in Queue off and Delete downloads when done on, play a downloaded episode near the credits. Use your custom two-finger swipe right for Skip Forward through the end. Does a Played row stay in Queue? Tell us what played next and whether the file cleared.

6. Start in Inbox. Refresh from Library and immediately switch to Settings. Swipe forward and back. If speech or focus pauses, tell us where and for how long.

Chapter 141 - The return trip, build 360

“Play it for me,” Renata said.

Kashe put the phone on speaker and backed up fifteen seconds.

“Sometimes they swim back.”

Renata laughed. “Well, now I want to know who takes the leash home.”

Kashe stopped the episode.

“What did you do that for?”

“I was waiting for you to quit laughing.”

From the speaker came the interviewer’s voice.

“Who takes the leash home?”

Kashe heard Renata draw a breath.

“Don’t,” she said. “I’d like to get to the answer this time.”

---

What to try first

Earshot 1.3.2 (361)

Please try these with VoiceOver.

1. With no refresh running, switch from Settings to Inbox. Try it again a few times. Does the first visit feel different? If speech pauses, tell us whether focus moved and how long it took to hear the next label.

2. Open an episode’s details and choose Done. What does VoiceOver say first? Check the next swipe. Repeat in a folder. If an episode arrives or leaves while you’re away, check the rows and count when you return.

3. Choose Refresh library. Switch right away to Inbox and then Settings. Swipe both ways as the refresh finishes and for five seconds afterward. Try a pull in Library too. Tell us when you felt a pause, the last control you heard and whether you heard the completion announcement before or after it.

4. In Now Playing, flick up or down on Playback speed. Try it while playing and paused. Did the speed change before VoiceOver read it? Check that you kept your place and that paused audio stayed paused.

Chapter 142 - The hook, build 361

“Granddad hangs it on a hook by the wheel,” the girl said. “The dog comes down in the morning and gets it.”

Kashe waited.

“So he brings it home himself?” the interviewer asked.

“About half the time.”

“What happens the other half?”

“He gets on the boat.”

Renata made a little noise.

“Go ahead,” Kashe said, pausing the interview. “What?”

“I was going to ask if she puts him in the other column again.”

Kashe reached for her coat.

“Are you going to play the rest?”

“I’ve got to go to work.”

“Send me the link.”

“I sent it to you Tuesday.”

“I know. I’m the one who sent it to you Monday.”

---

What to try first

Earshot 1.3.2 (362)

Please try these with VoiceOver. Some people hear a pause entering Inbox or near the end of a refresh. We’re checking whether the next swipe moves focus before speech catches up.

1. Open Library after launch. Swipe through a few shows while counts fill in. Visit Settings and come back twice. Can you use the rows right away? Do the counts match the shows?

2. In Library options, turn on Hide caught-up podcasts. A show with one unplayed episode should stay visible while its count is unknown. Mark that episode played. Once the count reaches zero, the show should disappear. Where does focus land? Turn hiding off, mark it unplayed, turn hiding back on and check that the show stays. Restore your setting.

3. With refresh idle, switch from Settings to Inbox twice. Open episode details and choose Done. Check the first label and next swipe. Repeat after marking an episode played. It should leave Inbox. Try a folder too.

4. If you use automatic downloads for queued episodes, check the next arrival from an auto-queued show. Expect one Queue entry and one download. With Wi-Fi only on, it should wait off Wi-Fi and start once when you reconnect. Check playback and Queue order.

5. Refresh from Inbox, go to Settings and swipe both ways through completion and for five more seconds. Repeat after opening Library. Try the Library refresh button and pull to refresh. Did focus or speech pause before or after completion?

6. In Discover, open Top Fiction. Load more through 25, 50 and 100 shows if available. Open a show and return. Check focus. In Now Playing, adjust speed while paused, then while playing. Does the new rate speak promptly? Check your place and paused state.

Please report build, iPhone model, iOS, approximate show count, exact action and whether refresh was running. Tell us when focus moved, when you heard the next words and when refresh ended. It’s fine to say you couldn’t tell. Leave out private titles and feed links.

Chapter 143 - Three minutes, build 362

Renata called that evening.

“Did you finish it?”

“I had three minutes left when I got here,” Kashe said.

“And?”

“I sat on the steps.”

“In this weather?”

“The last time I went in with three minutes left, you called me.”

“I can call back.”

“Give me a minute.”

“I thought you finished it.”

“I did. I’m listening to the dog part again.”

---

What to try first

Earshot 1.3.2 (366)

1. With VoiceOver on, flick quickly both ways through Inbox. Now go to Library, choose Refresh library and go straight back to Inbox. Try the same flicks while Earshot checks for new episodes. Try Settings and Library too.

2. Keep going as the check ends and for five seconds after. Did focus move when you swiped? When did you hear the next label? The completion message may still interrupt a label. Please tell us if you lose your place.

What changed since 362

One iPhone tester found Inbox much snappier during a refresh. I’d like to know how it feels with your shows.

Inbox loads missing episodes in small batches and reuses rows it already has. That sped up the first visit in our large-library tests. If an episode disappears as Inbox opens, Earshot skips it and keeps the others in order. On iOS 26, if Dismiss or Clear fails to save, you can try again from the same list.

Inbox does fewer repeat checks when a save has nothing to do with your folders. Hidden tabs do less work on each refresh update. Earshot checks your full list of shows for download limits only when needed. Your automatic download choices and Wi-Fi rules still apply.

During sync, Earshot skips rewriting subscriptions that already match. It reads fewer settings when checking for a pending follow or unfollow.

When you reopen Earshot, an unrelated sync update could send you back to an older spot before you pressed Play. Earshot now keeps the newer recovered spot. It also ignores late clock updates after an episode unloads. Your resume rewind setting still applies. Unexpected stops with AirPods are still under investigation.

Please check Queue order and actions, including moving both ways through podcast headings. If playback stops, note how far back it resumes. Send the build, iOS version and what you were doing. Leave out private titles and links.

Chapter 144 - The pencil, build 366

“Listen,” Kashe said.

“I know what the dog does.”

“Before that.”

She backed up the interview. There was a little scratch, then two taps.

“That’s her pencil,” Renata said.

“I know.”

On the table beside her, Kashe had been tapping the end of a pencil against the rim of her coffee cup.

She’d tried three cups before she got it right.

“Play it again,” Renata said.

Kashe tapped twice.

“There. That’s the part.”

Kashe put the pencil down.

“I haven’t pressed Play yet.”

---

What to try first

Earshot 1.3.2 (369)

1. With VoiceOver on, open Queue. Check that your usual episodes and a known download are there. If anything is missing, stop and tell me. Please keep the app installed.

2. Open Queue options, then Group queue, then By podcast. Start on the first podcast heading, below the Queue heading. Turn the rotor to Headings. Flick down a few groups, then flick up. Do you hear the same names in reverse order?

3. If your Queue is long enough, start over and go down 15 headings. Reverse immediately and count the moves back to the first podcast. Try 25 and 30 too. Tell me where you started, how many moves it took and where it skipped. Group numbers are fine.

4. On a podcast heading, choose Actions. Flick through the choices without double tapping. Do you hear Play Group first? If you normally move episodes or groups, tell me where focus lands after a move.

5. In Library, choose Refresh library. Go straight back to Queue and try the same flicks during the check and as it ends. If you hear a pause, tell me whether focus moved and when you heard the next label.

What changed since 366

This beta tries a different way of displaying podcast and folder headings when you browse a grouped Queue with VoiceOver. We’re testing whether it helps you move backward without skipping groups. Flat Queue, selection and drag editing keep their usual layout.

Earshot also avoids some extra Inbox checks when a refresh adds episodes directly to Queue.

I still need help checking long queues, activating actions and keeping your place after moving something. The refresh announcement may still interrupt a label. Please include your phone model, iOS version and build number. Leave out private titles and links.

Chapter 145 - The good cup, build 369

Renata called while Kashe was doing the dishes.

“Which cup was it?”

“The one with the chip.”

“You’re still drinking out of that?”

“No.”

Kashe rinsed the last spoon. She’d been meaning to throw that cup out since spring. The chip was right where her lip went.

“What do you use it for?”

Kashe put the spoon in the drawer. She took the cup off the windowsill and tipped it toward the phone.

Six pencils slid against the glaze.

“Your percussion section,” Renata said.

“Five of them are just pencils.”

---

What to try first

Earshot 1.3.2 (370)

1. Check shows, folders, Queue, downloads and playback position. If anything is missing, stop and tell me. Keep Earshot installed.

2. With VoiceOver, compare an episode’s Queue position with grouping off and by podcast. Search for that episode alone. Its number and total should match the full playback order. Try Headings both ways and Play Group in Actions.

3. In Library, open Discover podcasts, Browse categories, then a chart. Open a podcast far down the list. Go Back. Are you on that podcast? Flick forward. Try followed and unfollowed shows. In the tutorial, try Close Search after returning from a result.

4. Listening Places is opt-in. Use a new empty folder both phones can access. Anyone with access can read shared feed addresses and folder names. Never use private feeds. Leave automatic follow and unfollow off. Stop if the review shows anything you don’t want to share.

5. In Settings, Listening Places, choose the same parent folder on both phones. Verify a public test podcast. Turn on Exchange public subscriptions and folder sharing. On phone one, Sync Now, review everything and finish review. Let files arrive. On phone two, sync, review and apply the folder and show. Check for duplicates.

Playback is separate. For a public show, enable Share listening places on phone one and Receive playback places on phone two. Pause an episode on phone one and use Write Now. On phone two, use Sync Playback Now before loading it. Check where it starts.

6. For a republished episode, refresh the show in Library. Choose All and Newest to oldest. Check the title and date. Played episodes should stay played and hidden under Unplayed. Queued episodes should keep their place.

Real phones and live folder providers still need testing. Include iOS and build numbers, without private names or links.

Chapter 146 - The sixth pencil, build 370

By the time Kashe got home, Renata had sent her a recording.

Two taps. A pause. Two more.

“Wrong cup,” Kashe said.

“Listen to the end.”

She did. There was a little scrape, then a sound she knew from a hundred afternoons doing homework at the kitchen table.

“You sharpened it.”

“I thought that might help.”

Kashe reached into the chipped cup and found the short pencil with the flat end.

She’d spent a good ten minutes on the sidewalk getting it that way.

“Do you have a minute?” she asked.

“Yes.”

“Take your phone outside.”

---

What to try first

Earshot 1.3.2 (371)

1. Please update both phones before testing Listening Places. Keep sync off on 370. Check your shows, folders, Queue, downloads, history and playback positions. If anything is missing, stop and tell me. Keep Earshot installed. This update can’t undo changes already made or recall shared files.

2. Listening Places is optional. Use a new, empty test folder and only public test shows. Anyone with access can read shared feed addresses. Sharing folders can include every folder name, even empty folders and folders with only excluded shows. Leave automatic follow and unfollow off. Never share private feeds.

3. In Settings, Listening Places, try Exchange public subscriptions. Choose Sync Now and review both lists. Stop if anything looks wrong. After finishing review, turn on folder sharing. You should get another review before new details go out. If you turn off a shared detail during review, Earshot withdraws the subscription list until you finish review. If a write fails, check folder access and retry Write Now. Check both phones. Playback sharing and receiving are separate choices.

4. An unreadable subscription change should pause removals. A fresh connection shouldn’t carry removals from a different folder. Please report unexpected changes without sending private names, links or files.

5. With VoiceOver, open Library, Discover podcasts, Browse categories and a chart. Open a show well down the list and go Back. Wait a few seconds, then flick forward. Did you return to the show and hear its neighbor? Try followed and unfollowed shows. Check Queue positions, Headings both ways and Play Group during refresh.

I still need feedback from real phones and live folder providers. Please include the iOS and build numbers.

Chapter 147 - Half a block, build 371

“I’m outside,” Renata said.

“Find a rough piece of sidewalk.”

“Kashe, I’m in my slippers.”

“You said you had a minute.”

There was a scuff, a little traffic, then the sound of the pencil going back and forth across the concrete.

“Try it now.”

Two taps.

“Closer,” Kashe said.

Somebody in the distance asked Renata what she was doing.

“I’m on the phone with the woman who taught me this.”

“Who’s that?” Kashe asked.

“My neighbor. Hang on.”

A door shut. A few seconds later, three different pitches came through the phone.

Kashe sat up.

“Where’d you get the third one?”

“She brought a coffee mug.”

---

What to try first

Earshot 1.3.2 (374)

1. Open an episode with chapters. While the last chapter is playing, try Next chapter. With VoiceOver, use the Actions rotor on Skip forward. Try the visible Next chapter button too. Does playback move to the next queued episode or stop when there’s nothing left?

2. Open Chapters. Double-tap a chapter to jump to it. To leave one out, use Skip this chapter in the Actions rotor, or tap the checkmark without VoiceOver. Try Include this chapter to put it back. Mark the last chapter skipped, pause and resume just before it, then let it play up to the boundary.

3. If a stream fails and the episode has finished downloading, try resuming and seeking. Does what you hear match the position shown?

4. Refresh Library and move through Inbox. In Queue, group by Show and move through headings both ways. If you hear “No more headings” early, please tell me how far you got and whether a refresh was running. Search for one episode and check its full Queue position.

5. In Settings, try Navigation Preview, then Manage Tabs. What would you like to do with your tabs in the next update?

Listening Places is optional. If you test it, update both devices, use a new empty folder and public test shows only. Anyone with access can read shared feed addresses. Sharing folders can reveal every folder name. Review changes first and leave automatic follow and unfollow off. Please keep private details out of reports.

Chapter 148 - Leave that in, build 374

“Do it again,” Kashe said.

The three notes came back over the phone.

“No, the part after that.”

“What part?”

“Whatever you did when you put the cup down.”

Renata set the mug on the sidewalk.

“That’s it.”

“It’s a coffee cup, Kashe.”

“I know. Give me a second.”

She emptied the pencils out of her chipped cup and carried it into the kitchen. Two taps on the rim, one on the handle, then she set it down on the counter.

Too sharp.

She folded a dish towel in half and tried it again.

“Did you get it?” Renata asked.

“Almost.”

From the other end of the phone came a long scrape, a little hollow knock and a laugh.

“What was that?”

“My neighbor’s pulling up a chair.”

“Good,” Kashe said. “Put her on.”
