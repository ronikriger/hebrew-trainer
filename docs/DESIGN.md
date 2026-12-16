# Hebrew Trainer: product and learning design

Working name: **Hebrew Trainer**. An iPhone app that turns the Hebrew words you meet (in practice chats with Claude, at the ulpan, at the base, in a WhatsApp message) into dozens of tiny, spread-out reviews, and pushes you to *use* each word in real life.

## 1. The problem with "seeing a word once"

You remember a word because you have **retrieved** it many times, at growing gaps, in different ways, and **used** it for something real. Seeing it once, or rereading a list, feels productive but fades within days. The app is built around three verbs:

| Stage | What happens | Where |
|---|---|---|
| **Meet** | A short intro card: the word with niqqud, its sound, meaning, example, where it came from. | In a session, the first time a word comes up |
| **Recall, again and again** | 6–10 retrievals on the first days, then spaced out to weeks and months. Each recall is a harder kind of question. | Lock screen, home screen, notifications, 30-second sessions |
| **Use** | A daily mission: say it, write it, spot it, teach it. Done missions count as strong reviews. | Today screen, missions widget |

## 2. Spacing: when a word comes back

1. **Learning steps (day one).** A new word returns after **1 min → 10 min → 1 h → 4 h**. Four quick wins on day one, mostly from the lock screen or a notification.
2. **Long-term spacing: FSRS-4.5.** After the steps, every word gets a *stability* (how many days until recall drops to 90%) and a *difficulty*. The next review is set for the day recall is predicted to fall to **90%**: "just before you'd forget". Intervals grow (1 d, 3 d, 8 d, 3 weeks, 2 months...) and shrink again for words you miss.
3. **Lapses.** A missed review word drops into relearning steps (**10 min → 1 h**) and its stability is cut by the FSRS forgetting formula.
4. **A night away ends the steps.** A right answer 8 hours or more after the last one moves a word in its steps straight to long-term review: it has already lasted longer than the steps were testing for.
5. **Three memories per word.** Its meaning (pick the meaning, hear it, pick the Hebrew), understanding it in a sentence (read it in a sentence, fill the gap) and producing it (build it, type it, say it) each have their own FSRS card. The meaning starts with the steps above; the other two start once the meaning is in review, with shorter steps (**10 min → 1 h**), and a right first answer moves them straight to review. They affect each other:
   - right in a sentence, or producing it: you knew the meaning too, which counts as a Good review of the meaning;
   - the meaning forgotten: the other two lose strength by the forgetting formula and come back from tomorrow.
   A word is due when any of its ways is due, and it's asked once a day at most (outside its steps), in the way closest to being forgotten. Until it's mastered, a way that hasn't yet been shown on a day of its own is asked first.
6. **Fitted to your own memory.** Every answer goes into the word's record (time, way, grade). Once there are 150 reviews given half a day or more apart, including at least 20 misses, the app fits FSRS's 17 weights, plus the starting strengths of the sentence and producing ways, to the record, in the background, at most once a day. The fit is pulled toward the standard weights, and it's checked by 3-way cross-validation: the new weights are used only if they predict answers they didn't learn from at least 0.5% better. Progress shows how often the schedule expected you to remember against how often you did.
7. **Extra practice is always safe.** You can quiz as much as you like. Reviewing a word early is graded with its real predicted recall, so it adds a little stability without wrecking the schedule. Extra practice picks the words with the lowest predicted recall first.

### Grading from behaviour, not from buttons
In the app you never rate yourself. The answer decides the grade:

| What you did | Grade |
|---|---|
| Wrong answer | Again |
| Right, but slow (over 8 s) or after peeking at niqqud/audio | Hard |
| Right | Good |
| Right and fast on a production question (build or type the Hebrew) | Easy |

Only the widgets and notifications ask "Knew it / Didn't", because there's no room for more there.

**Typing is judged like a teacher would.** Niqqud, final letters, spaces and punctuation are ignored. Spelling with or without a ו or י for a vowel (כתיב מלא and חסר) is right, with a note. One wrong, missing or extra letter, or two swapped, in a word of 3 letters or more is a slip: Hard, shown with what you wrote against the word, and it comes back in the same round. Typing a different word from the list is a mix-up: wrong, and that word is put next to this one in later questions. One wrong or swapped tile in "build it" is a slip too.

## 3. Question ladder

The same word gets harder questions as it gets stronger. Variety is the point: each kind of question builds a different path to the word.

| # | Question | Skill | Used when |
|---|---|---|---|
| 0 | **Meet** card | exposure | first time only |
| 1 | **Recognize**: Hebrew → pick the meaning (4 options) | reading | new, learning |
| 2 | **Listen**: hear it → pick the meaning | listening | learning onward (if a Hebrew voice exists) |
| 3 | **True or false**: "תּוֹר = line?" | fast recognition | widgets, notifications, warm-ups |
| 4 | **Pick the Hebrew**: meaning → pick the Hebrew | recall | young words |
| 5 | **In context**: a sentence with a gap → pick the word | usage | when the word has an example |
| 5b | **Read it**: a real sentence with the word marked → pick what it means there | reading in context | when the word has an example |
| 6 | **Build it**: meaning → tap letter tiles in order | spelling, production | young and mature |
| 7 | **Type it**: meaning → type in Hebrew | full production | mature, if you have a Hebrew keyboard |

Distractors get harder too: early on they're random; for strong words they share a topic or first letter with the answer, or look nearly the same. Words you've mixed this one up with always come first.

### When a word counts as mastered

Getting a word right once shows little; getting it right in different ways, on different days, after a gap, shows you know it. A word is mastered when you say you already knew it, or when:

- it's right in **three ways**, each on its own day: its **meaning** (recognize, listen, pick the Hebrew), **in a sentence** (fill the gap, read it) and **producing it** (build, type, say);
- it's still right **a week or more** after the first time;
- you've written **a sentence of your own** with it (or used it in a mission).

Answers on the day you meet a word don't count. A miss in one way wipes that way's earlier right answers, and more right answers in it that day don't count. True or false can be guessed half the time, so it's never used to show a way.

Each day a word is due, the question targets the first way it hasn't shown. Once it has shown two ways, it asks for your own sentence, at most two per round; the rest wait in an untimed sentence round.

When you pick a wrong option, both words remember the mix-up (up to four each), and each comes back as a wrong option next to the other.

### Fading niqqud
Vowel marks stay on while a word is young. Once its stability passes **7 days**, it's shown bare, the way Israelis write, with a "Show niqqud" peek (peeking makes the grade *Hard*).

## 4. Where reviews happen

| Surface | What it does | Why |
|---|---|---|
| **Lock-screen widget** (rectangular) | Shows the most urgent word. Tap to reveal and answer in the app. | Seen 80+ times a day |
| **Lock-screen inline + circular** | "3 due · תּוֹר" and a ring of today's progress | A constant nudge |
| **Home-screen widget** (small, medium) | Interactive: reveal, then **Knew it / Didn't** without opening the app. Medium shows a 2-option quiz. | Reviews in 2 seconds |
| **Pop-quiz notifications** | 1–8 a day inside your waking hours. Long-press to answer from the notification (3 choices). Timed for when a word is about to drop below 90%. | Catches you in dead time |
| **30-second session** | The core loop: as many questions as fit in 30 s, finish the last one. | Waiting in line |
| **Situations** | "I'm in line / on the bus / at the base / at the makolet…" Starts a session of words for that place, plus a cheat card of phrases. Can run from a Shortcuts automation. | Words where you need them |
| **Siri and Shortcuts** | "Quiz me in Hebrew", "Add Hebrew words", "How many Hebrew words are due" | Hands-free, automations |

## 5. Use it today: missions

Each morning the app picks **3 missions** from words you met in the last two weeks, preferring ones that match your situations:

- **Say it:** "Ask *מִי אַחֲרוֹן?* when you join a line today."
- **Write it:** "Use *לְחַכּוֹת* in a WhatsApp message."
- **Spot it:** "Find *מִבְצָע* on a sign or in a shop."
- **Make a sentence:** write your own sentence. The app saves it as the word's personal example, and one tap copies it to check with Claude.
- **Teach it:** explain the word to a friend.

A completed mission is logged as a real-life use and graded *Good*: using a word is the strongest kind of review. Each word shows "Used 3× in real life".

## 6. Motivation without guilt
- **Daily goal:** finish your due words, or 3 sessions on a busy day.
- **Streak** with one free "rest day" a week. Army weeks are unpredictable.
- **4,000-word goal** ring: words with stability over 21 days count as *known*.
- **Forecast:** how many words come back each of the next 7 days, so a big pile never surprises you.
- **Heatmap** of the last 12 weeks.

## 7. Getting words in
- **Paste from Claude:** one button reads the clipboard. It understands the vocabulary tables from Hebrew practice chats (word | transliteration | meaning | root | gender | example), "word – translit – meaning" lines and CSV. You see a preview before saving.
- **Share sheet / Shortcuts:** "Add Hebrew words" takes any text.
- **Deep link:** `hebrewtrainer://add?text=...` lets a chat or note add words in one tap.
- **Manual:** a form with niqqud-aware duplicate checks.
- **Starter packs:** In line & offices, Everyday, Shopping, Getting around, Home, Health, Work, Army, Slang. Pick during onboarding.
- **New words per day** (default 10) keeps the pile manageable; your own imported words always go first.

## 8. Screens

1. **Onboarding:** what it does → pick packs and new words per day → pop quizzes and quiet hours → add the widget (illustrated steps).
2. **Today:** due count and big *Start 30 seconds* button, streak, today's missions, situation chips, 7-day forecast.
3. **Session:** timer bar, question card, answer feedback, summary (right / total, words strengthened, next comeback).
4. **Words:** search, filters (due, new, learning, known, by pack), swipe to suspend or delete; **word detail** with stats, next review, history, personal sentences, edit.
5. **Add words:** paste, preview, choose pack and tags, save.
6. **Progress:** 4,000 ring, heatmap, retention, forecast, hardest words.
7. **Settings:** new words per day, pop quizzes (count, hours), question types (typing on/off), niqqud fade, voice speed, rest day, export/import backup, reset.

## 9. Architecture

```
HebrewTrainer/
├─ Packages/HebrewCore/      Pure Swift, no UIKit. Builds and tests on Linux and iOS.
│   ├─ Models.swift           Word, CardState, ReviewLog, Mission, Settings
│   ├─ HebrewText.swift       niqqud strip, final letters, normalisation, letter tiles
│   ├─ FSRS.swift             FSRS-4.5 maths
│   ├─ Scheduler.swift        learning steps + FSRS + grading
│   ├─ QuizEngine.swift       question ladder, distractors, answer checking
│   ├─ SessionPlanner.swift   what to ask next (due, learning, new, extra)
│   ├─ Importer.swift         Claude tables, lines, CSV
│   ├─ Missions.swift         daily missions and situations
│   ├─ Stats.swift            streak, forecast, heatmap, retention
│   ├─ NotificationPlanner.swift  which word to ask, and when
│   ├─ Store.swift            JSON persistence (App Group), backups
│   ├─ WebSync.swift          the web app's sync format: read, write, merge newest-wins
│   ├─ PackAliases.swift      phrase ids the web app keeps for words on the 4,000 list
│   └─ Resources/starter.json starter packs
├─ App/                      SwiftUI app
├─ Widgets/                  WidgetKit extension (lock + home, interactive)
├─ Shared/                   code used by app and widgets (App Group store, intents)
└─ web/                      the web prototype
```

- **Storage:** one JSON file in the App Group container, so the app, widgets and notification actions all share it. Atomic writes; whoever writes reloads first. The web app saves to `localStorage` at once and mirrors it to IndexedDB, merging the two on start.
- **Sync, no server of our own:** every copy (Safari, the Home Screen web app, a computer's browser, the iPhone app) reads and writes one file, `hebrew-trainer-progress.json`, in a secret gist on your GitHub. Each word carries `at`, when it last changed; merging keeps the newer body of each word, so practice on one device is never undone by an older copy. Settings carry their own time (`sAt`), separate from the web app's daily missions (`mAt`), so a new device's defaults never win. Deletions are kept (`DEL`) so an older copy can't bring a word back. The file is compressed (`v: 3`, raw DEFLATE in base64, about a tenth of the size) and read with an ETag, so an unchanged gist costs one small request. The iPhone app works out `at` at sync time by fingerprinting each word against what it last synced, dating a change by the word's latest answer when that explains it. Regenerate `PackAliases.swift` when the starter packs or the word list change.
- **No account of ours, no AI at runtime:** running cost $0 beyond the Apple developer account. Backups: a file you save (the iPhone app also reads the web app's), copy and paste of compressed progress in either direction, and iCloud device backup.
- **Speech:** `AVSpeechSynthesizer` with the built-in Hebrew voice.
- **iOS 17+**, needed for interactive widgets and App Intents.

## 10. Learning engine additions

- **New words follow your workload.** Your daily number is the most. It drops when reviews due exceed what you usually answer in a day (the median of your last 14 practice days, after 3), and when you've got fewer than 75% of young words right over the last week (fewer than 60%: none until that improves). Today says why.
- **Word families.** 1,706 of the 4,000 have a root (from Wiktionary, checked by hand). Of the next 30 new words, those whose family you already know come first. Meeting one starts with a guess at its meaning from the family, then the word; its page lists the family.
- **Sentences you can read.** 16,387 example sentences (Tatoeba) are matched to the words in them. A sentence question uses the one with the fewest words you don't know yet, so it tests this word and not the others, and avoids the one it used last time.
- **The core is one file** (`web/src/core.js`, tested by `web/test/core.test.js`) shared by the app and the background fitting.
