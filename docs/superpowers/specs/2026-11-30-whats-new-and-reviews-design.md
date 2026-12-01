# What's New, onboarding points, and the review ask (both apps)

Approved mockup: `Lineform-mobile/docs/mockups/whats-new-and-reviews.html` (round 3, 2026-11-30).
Open it through a local web server so the intro shader shows (the README in
`Lineform/Resources/FirstLaunchIntro` has the command).

## Rules from Carlos

- Every line of copy is two lines or fewer on iPhone and Mac, and the words are the same on both.
- No sync service is named ("the cloud service you use"), not iCloud and not Dropbox.
- Nothing risky with Apple's rules: no stars we draw that can be tapped, no "are you happy?" sorting,
  no made-up proof. Lineform is free; say so.
- Built in, switched off. Nothing ships to people until Carlos says so.

## 1. Onboarding points (iPhone first run, Mac welcome card)

Five points, same words on both:

| Symbol | Title | Text |
|---|---|---|
| lock | Free and private | No account, nothing to sign up for. Your writing stays yours. |
| laptopcomputer.and.iphone | On Mac and iPhone | Plain Markdown files, synced with the cloud service you use. |
| doc.richtext | More than text | Images, tables, math and diagrams. Export styled PDFs. |
| accessibility | Made to be read | Reading themes, accessible fonts and read aloud. |
| sparkles | Your own AI, if you want it | Connect your own AI provider to ask about or edit a note. |

## 2. What's New (people who already use Lineform)

- `WhatsNewRelease.current` (LineformCore) names the release: id `2.0`, `isEnabled = false`.
- Shown once per release id, when: enabled, the app's version is at least the release's, the person
  finished onboarding on an EARLIER launch, and they haven't seen it. New users never see it:
  finishing onboarding marks the current release seen.
- Debug builds: `LINEFORM_SHOW_WHATS_NEW=1` shows it on every launch whatever the flag says (QA,
  owner review). Release builds can't force it.
- Mac: a card over the first editor window at launch, styled like the welcome card. iPhone: a
  sheet over the page, never over first run, never while the keyboard is up; announcements wait.
- Step 1 copy (Mac / iPhone differ only in the other app's name):
  - Lineform for iPhone (Mac) / Lineform for Mac (iPhone): "Your notes on your phone too." /
    "Your notes on your Mac too." + "Get it on the App Store" (same listing: universal purchase,
    id 6800480078).
  - Bring your own AI: "Connect your own provider to ask about or edit a note."
  - More than one workspace: "Add folders from the cloud services you use, in Settings."
  - Continue.

## 3. The review ask (step 2 of the same card)

- Top: Lineform's real first-launch intro (`FirstLaunchIntro/index.html`): the wordmark writes
  itself over the glass shader, colour field at the iPhone welcome's strength (1.8). No tagline,
  no Start button. System font (SF Pro), like onboarding. The card is always light, like onboarding.
- "Help Lineform grow" / "It's free, with no ads or account. Reviews help people find it."
- Tags: Free · No ads · Mac and iPhone.
- "Not happy? Send feedback" (everyone, always) → email to support@lineform.app with the app
  version and OS filled in.
- **Rate Lineform** → Apple's own star sheet (`AppStore.requestReview(in:)`). If Apple's sheet
  doesn't appear within a second (Apple allows it three times a year; TestFlight never shows it),
  Lineform opens the App Store's write-a-review page instead.
- After Rate: "Want to say more?" / "A few words in a review help people decide. Sharing helps
  too." with **Write a review** (App Store write-review page) and **Share Lineform** (share sheet
  with the App Store link).
- Not now closes.
- Shown only after What's New. Owner, 2026-11-30: ask often (it's free), within Apple's rules,
  never more than once a week, and never again once someone tapped Rate.
  - `ReviewAskPolicy`: after Rate (card, About or Help), nothing asks again. The card comes with
    each What's New, no sooner than 60 days after the last one. Apple's automatic prompt waits 7
    days after the card.
  - `AutomaticReviewCadence` (both apps): after 3 sessions with a saved write spanning 3 days, then
    with each new version or every 30 days, whichever comes first, never within 7 days of the last
    ask. Apple shows its sheet at most three times a year, so weekly asks would spend all three
    in the first weeks; 30 days spreads them out.
- Lineform can't know whether someone actually left a rating (Apple doesn't say); tapping Rate is
  treated as having rated.

## 4. Always there

- iPhone, word menu ▸ About: Rate Lineform, Send Feedback, Share Lineform, Lineform for Mac.
  (The mockup drew a Settings group; the iPhone keeps these links in About, so they go there.)
- Mac, Help menu: Rate Lineform…, Send Feedback…, Share Lineform…, Get Lineform for iPhone….

## Decided calls (small, made here)

- Version 2.0 is the release id; the marketing version bump happens at ship time, not now.
- Asks are frequent (see § 3); nothing is "never again".
- The card follows onboarding's fixed light look in Dark Mode (the intro has no dark version).
- Mac write-review link uses `macappstore://`; everything else `https://apps.apple.com/app/id6800480078`.
- The review step's artwork is the real intro, laid out at a screen's height and cropped to its
  middle band (the shader's swirls scale with the page; a short page drew them small and pale).
  That band is the welcome's calmest part, so its colour field is 2.4 rather than 1.8.
- "Want to say more?": Write a review opens the review page and closes the card; Share stays.
  The iPhone sheet closes with a swipe down; the Mac card with Esc.
- A "New task" that turns the flag on is the only step left before this ships: flip
  `WhatsNewRelease.current.isEnabled` and bump the marketing version to 2.0 at release.

## Built (2026-11-30)

- LineformCore: `WhatsNew.swift` (`WhatsNewRelease`, `WhatsNewGate`, `AppVersionOrder`,
  `ReviewAskPolicy`), `LineformLinks` (App Store, write-review, feedback mail, `IntroArtworkScript`).
- iPhone: `LineformiOS/FirstRun/WhatsNewSheet.swift`, presented from `DocumentScreen`
  (`canPresentWhatsNew`; announcements and the automatic review prompt wait), About rows.
- Mac: `Lineform/App/WhatsNewCard.swift` (`WhatsNewPresenter`, launched from
  `LineformAppDelegate`; never with the first-launch intro), Help menu items in `AppCommands`.
- Finishing onboarding on either app marks the release seen.
- No "Also new" line (owner, 2026-11-30): the three headlines only.
- The review step's wordmark sits low in the artwork band, close to the title (owner, 2026-11-30).
- Send feedback opens a new email to support@lineform.app (the contact the privacy and terms pages publish); there is no feedback page.
