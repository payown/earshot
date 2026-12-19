# Adjacent podcast headings in Queue

The reported jump from the second Disney heading directly to Double Tap
remains open for a physical Headings rotor check.

## Source and fixture

On 19 December 2026, the Debug test build used source `11872522`, the
Navigation Preview configuration, Xcode 27.2 and an English iOS 27.2
iPhone 17 Pro simulator. The speech log retains the runner's AX351 prefix.

QueueRepository.groupedQueue groups by podcast persistent ID. QueueGroup.id
and the focus binding use the podcast's identity through QueueGroup.Kind.
QueueScreen renders a Section for each group with a Text header carrying
the displayed name, episode count and isHeader trait. Its custom actions
operate on the group. The system controls heading navigation.

The disposable seed puts Double Tap before two subscriptions named Disney.
A public-style feed and a members-only-style path use reserved .invalid
domains without credentials. This exercises separate stored identities
without requesting a feed. The control changes only the second title to
Adventure.

## Results

All three grouping tests and all three VoiceOver speech tests passed.
The tree contained two separate “Disney, 2 episodes” elements. Heading
centers from top to bottom were approximately 190, 354 and 585 points.
VoiceOver spoke “Disney, 2 episodes Heading Actions available” twice
while moving forward through the intervening episodes.

Reversing immediately at the second Disney heading with sequential
movement reached Twilight crossing, Harbor lights, the first Disney
heading, Opening, then Double Tap. Reversing after Morning ferry also
reached both Disney headings. The distinct-title control followed the
same order when reversing at Adventure.

The installed XCUIVoiceOverService exposes sequential movement, movement
into and out of groups, and speech output. It cannot select the Headings
rotor. These observations cover the tree and ordinary traversal only.

Run the staged speech cases individually with
`python3 scripts/accessibility/run.py speech --case testDuplicateHeadingsImmediate`,
substituting `testDistinctHeadingsImmediate` or `testDuplicateHeadings`
for the other cases. The standard runner uses its own Debug build overrides.

## Minimum phone check

With Queue grouped by podcast, place two same-named groups with different
first episode titles after Double Tap. Start on Double Tap, set VoiceOver's
rotor to Headings, swipe down twice and immediately swipe up once. Expect
the first Disney heading. Swipe right once to identify its first episode.
Record the app build, iOS version, heading spoken and neighboring episode.
If it skips, repeat with distinct titles and report whether scrolling was
needed. Omit feed addresses.
