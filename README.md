# Hebrew Trainer

The words from your Hebrew practice go on your lock screen, into 30-second quizzes, into pop quizzes and into daily real-life missions. Each word comes back just before you'd forget it (FSRS-4.5 spaced repetition), and gets harder each time: recognise it, hear it, find it in a sentence, spell it, say it out loud.

There are two versions of the same learning loop:

- **A phone web app you can use today.** Open it in Safari on your iPhone and add it to your Home Screen. It runs full-screen and offline, and keeps your words on the phone.
- **The native iPhone app** with the real lock-screen widget, home-screen widgets, pop-quiz notifications you answer without opening the app, and Siri shortcuts.

The product and learning design is in [docs/DESIGN.md](docs/DESIGN.md).

## Try it on your phone

1. Open **https://ronikriger.github.io/hebrew-trainer/** in **Safari** (not the GitHub or Claude app).
2. Tap **Share** (the square with the arrow), scroll down, tap **Add to Home Screen**, then **Add**.
3. From then on, open **Hebrew** from the icon. It runs full-screen and works without a connection.

Safari and the Home Screen icon keep **separate copies** on the phone. If you practised in Safari first, the Safari page shows **Copy my progress**: tap it, open the icon, then **Settings › Your data › Paste progress**.

### Keep it saved on every device

Every answer is saved on the device the moment you give it, in two places on the device, so closing the app, swiping it away or turning the phone off loses nothing.

To have the same progress on your phone, your computer and the iPhone app, turn on sync once on each:

1. On the first device, open **Settings › Sync between devices** and tap **Make a GitHub token**. GitHub opens with only **gist** ticked. Set **Expiration** to **No expiration**, tap **Generate token**, copy it, paste it in the app and tap **Turn on sync**. Your progress goes into a secret gist on your GitHub, a private file only you can see.
2. On that device tap **Copy code for another device**, and paste the code into **Settings › Sync** on each other device (the computer's browser, the iPhone app). The same token also works.

After that, each copy sends its changes about 20 seconds after you stop answering (and when you close it), and fetches the others' when you open it. Each word keeps whichever copy changed last, so practice on any device is never undone; if you practise on two devices while offline, both sets of answers are kept when they reconnect. A new device never replaces your settings with its defaults.

**Without sync**, progress moves by copy and paste: **Copy progress** on one copy, **Paste progress** on the other (each word keeps its newer copy). **Save a backup** makes a file you can restore on any copy of the web app, or in the iPhone app.

**The old claude.ai version** now only holds your earlier progress: open it, tap **Copy my progress**, then paste it in the new app.

The site is published to GitHub Pages from the `gh-pages` branch (the same setup as Limud). Every push to `main` that changes `web/` rebuilds it ([.github/workflows/web.yml](.github/workflows/web.yml)); an open copy of the app picks up the new version the next time it starts with a connection.

## The goal: master the 4,000 most common words

The app holds the 4,000 most common words of spoken Israeli Hebrew, ranked by how often they appear in Hebrew subtitles, each with niqqud, transliteration, meaning and, for most words, a real example sentence.

A word counts as **mastered** when you say you already know it, or when all of these are true:

- **You understand it three ways, each on a different day:**
  - **its meaning**: pick the meaning, hear it, or pick the Hebrew;
  - **in a sentence**: fill the gap in a real sentence, or read it inside one and say what it means there;
  - **producing it**: build it from letters, type it, or say it.
- **It lasts:** you're still right a week or more after the first time.
- **You use it:** you write a sentence of your own with it, or use it in a real-life mission.

Some answers don't count:

- Answers on the day you meet a word, because you've just seen the answer.
- After a miss, the earlier right answers in that way. That way has to be shown again on another day.
- True or false, because it can be guessed half the time.

Each day a word is due, it's asked in a way it hasn't shown yet: meaning first, then in a sentence, then producing it. Once it has shown two ways, it asks for a sentence of your own. An ordinary round asks for at most two sentences; the rest wait in an untimed sentence round on Today.

With normal spacing a word comes back about 1, 5 and 20 days after you meet it, so it's mastered about three weeks after you start it. After the first few weeks, words reach mastered at about the rate you start them.

The word page shows each step: which ways are done and when, when the week is up, and your sentence. Mastered words still come back for review, months apart; if you miss one, it is unmastered until you get it right again on a later day.

**Mix-ups:** when you pick a wrong answer, both words remember it. The feedback names the word you picked, that word comes back as a wrong option next to this one, and the word page offers to practise them side by side. For words you know well, wrong options also include look-alikes with nearly the same letters.

**Sort the 4,000** goes through the list quickly: "I know it" or "Don't know". Some words you mark as known get a quick check first, so the count stays honest: harder words more often (rarer, longer, verbs and adjectives, several meanings: about 8% for a common little word, about 50% for a rare verb), and every word more often if your checks go wrong. Known words come back for a check months later; the rest are taught in order of frequency, with your own words first.

**Search** in Words finds the best match first: an exact meaning, Hebrew or sound, then words that start with it, then words that contain it. Hebrew seen with a prefix finds the word itself (הבית finds בית), and sounds match loosely (chaim finds חיים).

The 4,000-word list was checked entry by entry; `python3 scripts/check_words.py web/src/top4000.json` flags likely problems.

## How it helps you remember

| | |
|---|---|
| **Many short reviews** | Every word is reviewed again and again, each time a little later: in 1 minute, 10 minutes, an hour, then days and weeks. A word you miss comes back in the same session and on short gaps until it sticks. |
| **Questions that get harder** | meet → pick the meaning → hear it → true or false → pick the Hebrew → fill the gap in a sentence → **read it in a sentence** → build it from letters → type it → **say it out loud**. Your answer and your speed set the next review. |
| **Speaking** | "Say it in Hebrew" listens with speech recognition (where the phone allows it) or lets you say it, reveal it and check yourself. |
| **Memory hooks** | A sound-alike or a funny picture for each word, shown when you meet it and whenever you miss it. When a word keeps slipping, the app asks you to write one, or copies a request for Claude to suggest one. |
| **Your own sentences** | Every word asks for a sentence of your own before it's mastered. Sentences you write become gap-fill questions for that word. |
| **Real life** | Three missions a day: say a word in line, text one to a friend, spot one on a sign, write your own sentence. "Where are you?" practises the words for the café, the bus, the base, the clinic… |
| **Quizzes everywhere** | Lock-screen widget, pop-quiz notifications, Siri. In the web app: a quick check at the top of Today, and calendar reminders a few times a day that open straight into a quiz. |
| **Niqqud fades** | Vowel marks show while a word is new, then disappear, because Israelis write without them. |
| **Progress** | Mastered words out of 4,000 (learned vs already known), a projected date once you have three weeks of practice, words by stage, practice days, what's coming up, tricky words. |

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

### Sync with the web app

**Settings › Sync with your phone's browser and computer** uses the same private gist as the web app. Paste the code from the web app's **Copy code for another device** (or the same GitHub token). The token is kept in the iPhone's Keychain. **Copy progress** and **Paste progress** under **Your data** move progress to and from the web app without sync, and **Restore from a backup** also reads backup files saved by the web app.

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
Packages/HebrewCore/        All the learning logic, pure Swift, with 81 unit tests
  FSRS.swift, Scheduler.swift   Memory model and review timing
  Mastery.swift, WordList.swift Your mastery rule, sorting, and the 4,000 words
  Store.swift                   Saving: progress only, every answer appended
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
rust/hebrew-core/           The same engine in Rust, checked answer for answer against Swift
.github/workflows/          Web publishing, iPhone build, tests
```

### Run the logic tests

```bash
cd Packages/HebrewCore
```

```bash
swift test
```

They cover the memory model, the mastery rule, sorting, the question builder (speaking included), the importer, sessions, missions, streaks, notifications, saving (including a phone that dies mid-save), loading older saved data, and a 30-day simulation that keeps the daily review load reasonable. `swift test -c release --filter SpeedTests` prints timings.

### The engine in Rust

[`rust/hebrew-core`](rust/hebrew-core) is the same engine rewritten in Rust, with the Swift and Rust code side by side in its README. It replays 40 days of practice and matches Swift on every one of 1,017 answers, and each engine opens the other's save files. It's 4 to over 100 times faster, but the Swift app already responds in under 40 ms, so the app stays on Swift for now.

## Word list sources

- Frequency: [FrequencyWords](https://github.com/hermitdave/FrequencyWords) (OpenSubtitles 2018), CC BY-SA 4.0.
- Base forms: [Universal Dependencies Hebrew treebanks](https://universaldependencies.org/), CC BY-SA 4.0.
- Meanings: [Wiktionary](https://en.wiktionary.org/) via [Kaikki](https://kaikki.org/), CC BY-SA 4.0.
- Example sentences: [Tatoeba](https://tatoeba.org/), CC BY 2.0 FR.
- Roots (word families): [Wiktionary](https://en.wiktionary.org/) via [Kaikki](https://kaikki.org/), CC BY-SA 4.0, checked by hand.

`web/src/top4000.json` is shared under CC BY-SA 4.0, and `web/src/sents.json` under CC BY 2.0 FR.

## Status

- `HebrewCore` builds and its 86 tests pass (one more only writes the files Rust compares against). The Rust engine's tests pass too, on every push.
- The iPhone app, with the 4,000 words, the mastery rule and sorting, compiles with Xcode on GitHub's Mac. It hasn't run on a real iPhone yet.
- The web app was tested on an emulated iPhone 13 and on desktop:
  - every question type, including speaking with the self-check;
  - adding words with memory hooks;
  - editing a word;
  - backup and restore into a fresh browser;
  - the calendar reminder file;
  - offline start;
  - dark mode;
  - twelve simulated days of learning, sorting and mastery, with a reload at the end;
  - the mastery rule step by step: the day you meet a word, the three ways, the week, a miss wiping a way, mix-ups, the reading question, at most two sentences in a round, the sentence round, the word page, and a reload;
  - sync between a phone and a computer against a stand-in for GitHub: connecting, working on both at once, offline changes, restarting while offline, deleting a word. The real GitHub calls are made only from your devices.
- Speed, on a simulated phone with the CPU slowed 4× and 1,800 words started: every tap under 40 ms, opening about 0.3 s.
