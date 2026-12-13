# Hebrew Trainer

The words from your Hebrew practice go on your lock screen, into 30-second quizzes, into pop quizzes and into daily real-life missions. Each word comes back just before you'd forget it (FSRS-4.5 spaced repetition), and gets harder each time: recognise it, hear it, find it in a sentence, spell it, say it out loud.

There are two versions of the same learning loop:

- **A phone web app you can use today.** Open it in Safari on your iPhone and add it to your Home Screen. It runs full-screen and offline, and keeps your words on the phone.
- **The native iPhone app** with the real lock-screen widget, home-screen widgets, pop-quiz notifications you answer without opening the app, and Siri shortcuts.

The product and learning design is in [docs/DESIGN.md](docs/DESIGN.md).

## Try it on your phone

1. Open the site from this repository's **About** box (top right on GitHub). The link looks like `https://<your-github-username>.github.io/hebrew-trainer/`.
2. In Safari, tap **Share**, then **Add to Home Screen**, then **Add**.
3. Open **Hebrew** from your Home Screen. It works without a connection.

The site is published automatically from `web/` on every push to `main` (see [.github/workflows/web.yml](.github/workflows/web.yml)). To turn it on once:

1. On a free GitHub plan, Pages only works for public repositories. If this one is private: **Settings › General › Danger Zone › Change visibility › Public**.
2. **Settings › Pages › Build and deployment › Source: GitHub Actions**.
3. **Actions › Web app › Run workflow**. The link appears on the run's summary and under **Settings › Pages**.

Until then, open `web/index.html` from any static host, or on a computer with `python3 -m http.server` in `web/`.

## How it helps you remember

| | |
|---|---|
| **Many short reviews** | Every word is reviewed again and again, each time a little later: in 1 minute, 10 minutes, an hour, then days and weeks. A word you miss comes back in the same session and on short gaps until it sticks. |
| **Questions that get harder** | meet → pick the meaning → hear it → true or false → pick the Hebrew → fill the gap in a sentence → build it from letters → type it → **say it out loud**. Your answer and your speed set the next review. |
| **Speaking** | "Say it in Hebrew" listens with speech recognition (where the phone allows it) or lets you say it, reveal it and check yourself. |
| **Memory hooks** | A sound-alike or a funny picture for each word, shown when you meet it and whenever you miss it. When a word keeps slipping, the app asks you to write one, or copies a request for Claude to suggest one. |
| **Your own sentences** | Sentences you write in missions become gap-fill questions for that word. |
| **Real life** | Three missions a day: say a word in line, text one to a friend, spot one on a sign, write your own sentence. "Where are you?" practises the words for the café, the bus, the base, the clinic… |
| **Quizzes everywhere** | Lock-screen widget, pop-quiz notifications, Siri. In the web app: a quick check at the top of Today, and calendar reminders a few times a day that open straight into a quiz. |
| **Niqqud fades** | Vowel marks show while a word is new, then disappear, because Israelis write without them. |
| **Progress** | Known words towards a 4,000-word goal with a projected date, words by stage, practice days, what's coming up, where you practise, tricky words. |

## Add your words from Claude

At the end of a Hebrew practice chat, ask Claude:

> Please give me today's Hebrew words as a table with these columns: Hebrew (with niqqud) | Transliteration | Meaning | Example sentence | Example translation | Memory hook (a short, vivid way to remember it)

Copy the answer and paste it in **Add**. Lists like `שָׁלוֹם – shalom – hello` work too. Your words always come before starter-pack words.

## The iPhone app

### With a Mac

You need Xcode 15 or later and an iPhone on iOS 17 or later.

1. Open `HebrewTrainer.xcodeproj` in Xcode.
2. In `project.yml` (or in Xcode, target › Signing & Capabilities for **both** targets):
   - set `DEVELOPMENT_TEAM` to your Apple team ID;
   - set `BUNDLE_ID_PREFIX` to something you own, for example `com.yourname`.

   The App Group id follows automatically (`group.<prefix>.hebrewtrainer`). If you edit `project.yml`, regenerate the project:

   ```bash
   brew install xcodegen
   ```

   ```bash
   xcodegen
   ```
3. Pick your iPhone as the run destination and press Run.
4. Add the widget: lock the phone, touch and hold the lock screen › Customize › Lock Screen › tap the box under the clock › Hebrew Trainer.

A free Apple ID can run the app on your own phone for 7 days at a time. The App Store needs the $99/year developer account.

### Without a Mac

Every push builds the app on GitHub's Mac machines ([.github/workflows/ios.yml](.github/workflows/ios.yml)). The run's **Artifacts** include `HebrewTrainer-unsigned-ipa`. A sideloading tool such as Sideloadly or AltStore can sign it with your Apple ID and install it. With a free Apple ID it has to be refreshed every 7 days, and the widgets need the App Group to match your signing.

## Project layout

```
web/                        The phone web app (GitHub Pages)
  src/app.html                Source of the page
  src/packs.js                Starter words for the web app
  index.html                  Built page: python3 scripts/build_web.py
  manifest.webmanifest, sw.js, icons/   Home Screen install and offline support
project.yml                 XcodeGen spec (the .xcodeproj is generated from it)
HebrewTrainer.xcodeproj     Ready to open in Xcode
Packages/HebrewCore/        All the learning logic, pure Swift, with 45 unit tests
  FSRS.swift, Scheduler.swift   Memory model and review timing
  QuizEngine.swift              Question ladder, distractors, grading, speaking
  Session.swift                 30-second sessions; missed words come back
  Missions.swift                Situations, missions, starter packs
  Importer.swift                Reads tables and lists pasted from Claude, memory hooks included
  NotificationPlanner.swift     Pop-quiz timing
  Stats.swift                   Streak, forecast, heatmap, stage history
  Resources/starter.json        116 starter words in 9 packs, with niqqud and examples
App/                        SwiftUI app (iOS 17+)
Widgets/                    WidgetKit extension: lock-screen and home-screen widgets
Shared/                     Code used by both: App Group storage, theme, widget intents
.github/workflows/          Web publishing, iPhone build, tests
```

### Run the logic tests

```bash
cd Packages/HebrewCore
```

```bash
swift test
```

They cover the memory model, the question builder (speaking included), the importer, sessions, missions, streaks, notifications, storage, loading older saved data, and a 30-day simulation that keeps the daily review load reasonable.

## Status

- `HebrewCore` builds and its 45 tests pass.
- The web app was tested on an emulated iPhone 13 and on desktop:
  - every question type, including speaking with the self-check;
  - adding words with memory hooks;
  - editing a word;
  - backup and restore into a fresh browser;
  - the calendar reminder file;
  - offline start;
  - dark mode.
- The SwiftUI and WidgetKit code passes a syntax check. The "iPhone app" workflow compiles it with Xcode on every push; check the **Actions** tab for the result.
