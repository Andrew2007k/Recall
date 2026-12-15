# Using Recall

A new library starts empty. Use **Import** to open a deck, or choose **Add card** and save your first prompt.

## Start studying

- **Today** combines due cards with a daily allowance of new cards across all decks. New libraries start at 20, and updates keep your existing limit. The deck table shows the total unseen cards. The daily goal counts answers, including repeats.
- Select a deck or use the play button beside a unit. **Practice** can shuffle a subset by tag, star, difficulty or new status. Choose **Missed today** to revisit terms you rated Again in any scheduled session today. Practice ratings leave the schedule, history and daily goal unchanged.
- Use the keyboard button to write a response and compare it yourself. The speaker reads a side aloud. Select a picture to enlarge it.
- **Card browser** searches questions, answers, extras, decks and tags. The menu on a card can bury, suspend, resume, set due today or delete it. **Difficult** shows recent Again or Hard ratings and cards with three or more review lapses.
- **Add card** creates a basic card, a reversed pair, or a cloze prompt such as `The {{c1::hippocampus}} helps form memories.` Attach local images or audio. Use `::` between levels when naming decks.
- In **Settings**, switch between frosted glass and graphite, change answer text size, adjust daily limits, or keep related cards on different days.

| Key | Action |
| --- | --- |
| Space | Reveal, then rate Good |
| 1 / 2 / 3 / 4 | Again / Hard / Good / Easy |
| ⌘Z | Undo a review or skip, up to 50 recent actions |
| S / E / B / R | Star, edit, bury until tomorrow, read aloud |
| Esc | End the session |
| ⌘1 / ⌘2 / ⌘3 | Today, browser, statistics |
| ⌘F / ⌘N / ⌘O / ⌘, | Search, add card, import, settings |

Press Return in a typed response to reveal the answer. The letter shortcuts pause while typing.

## Scheduling and storage

Recall runs FSRS-6 in Swift using the standard 21 parameters. It estimates stability and difficulty for each term from your ratings, accounts for elapsed local calendar days, and uses a **90% target retention** by default. Your measured scores can differ from this target. Adjust it from 85% to 95% in Settings. A higher target generally brings cards back sooner. Changes take effect on each new rating.

Use **Again** if you forgot the answer or needed a hint, **Hard** if you got it right with effort, **Good** for normal recall, or **Easy** if you knew it instantly. Again and Good on a new card schedule one and ten minutes respectively. Good on the last learning step graduates the card. A missed review returns in ten minutes. Subsequent intervals use the FSRS estimate, rounded to whole days. Scheduling is deterministic. No network connection, user-specific weight fitting, AnkiWeb sync or add-ons are involved.

The first update replays your existing ratings to initialize each card's memory state. It keeps all dates and learning steps intact. For imported cards with existing intervals but no log, the prior interval approximates stability. The math follows the [FSRS scheduler reference](https://github.com/open-spaced-repetition/py-fsrs/blob/main/fsrs/scheduler.py).

Review changes and their history entries commit together in the local SQLite database. The old Library.json stays untouched as a pre-upgrade snapshot. Use the app's backup command for current data.

The app saves to `~/Library/Application Support/RecallCards`. Use **File → Back Up Library** for a portable `.recall` archive containing cards, media, scheduling, review history and daily targets. Window appearance, typing preference and font size are local Mac preferences. Importing a backup replaces the library after confirmation and saves the previously loaded nonempty library as `Before restore.recall` in that folder.

## File compatibility

- Open or drop one `.apkg` or `.colpkg` at a time. Both classic and current Zstandard packages are supported. Raw `.anki2`, `.anki21` and `.anki21b` files must be closed, complete copies. Export a package from Anki for the most reliable media and recent changes.
- Package imports merge cards, skipping existing note GUID and card ordinal pairs. Shared decks start fresh by default. Collection imports default to keeping intervals, approximate due dates and suspensions. Anki review logs, deck options and FSRS memory state are not imported.
- Templates are converted to editable individual cards. Basic and reversed cards, common conditional fields, cloze deletions, tags, lists, emphasis, images and local sound clips are supported. Complex CSS, scripts, image occlusion, MathJax, video and custom template filters may display incompletely. Review unfamiliar decks in the browser first. Recall does not execute card scripts or fetch remote resources.
- UTF-8 CSV, TSV and delimited TXT accept Front and Back as the first two columns. Header names can also include Extra, Tags and Deck. Common Anki text headers are understood. Text imports create basic cards.
- Use the deck menu to export a particular deck or **File → Export Anki Deck** for the selected scope. This produces a content-only `.apkg` with independent basic notes and referenced media. It creates new note identities, so importing into a collection containing the original notes can create duplicates. Use a Recall backup to preserve progress.
- Archive members are limited to 512 MiB each, with a 4 GiB extraction budget. Very large collections may take time to save.

Reference workflows are described in the Anki manual for [studying](https://docs.ankiweb.net/manual/studying), [packaged decks](https://docs.ankiweb.net/manual/importing/packaged-decks) and [text imports](https://docs.ankiweb.net/manual/importing/text-files).
