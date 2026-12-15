# Recall for macOS

A native flashcard app for learning terms. Bring an Anki deck, make your own cards, or try the [Spanish sample](Examples/Spanish.tsv). Recall schedules reviews with FSRS-6 and saves progress locally. No login, subscription, or internet connection is required to study.

**[Download Recall for Mac](https://github.com/Andrew2007k/Recall/releases/download/v1.1.2/Recall-1.1.2-macOS-universal.dmg)** · [Release notes and checksums](https://github.com/Andrew2007k/Recall/releases/latest) · [Install with an agent](AGENTS.md)

Requires **macOS 15 or later**. The disk image includes Apple silicon and Intel builds.

## Install

1. Open the downloaded disk image and drag **Recall** into **Applications**.
2. Eject the disk image. Press **⌘ Space**, type **Recall**, and press **Return**.
3. Click **Import** to open a deck or **Add card** to start from scratch.

**First launch** — This release has an ad-hoc signature and has not been notarized by Apple. Gatekeeper may block the download. If you trust this release and macOS says it cannot verify the developer, open **System Settings → Privacy & Security** after the first launch attempt and choose **Open Anyway** for Recall if available. Follow [Apple’s instructions](https://support.apple.com/en-us/102445). If the Mac reports malware, damage, or an organization policy, stop. Keep system security enabled.

To update, back up your library from the File menu, quit Recall and replace the app in the same folder. The library lives separately.

![A Spanish flashcard with its translation, example sentence, and four review buttons](docs/review.png)

## Build and install locally

With current Apple Command Line Tools or Xcode, run the following in Terminal. If the tools are missing, run `xcode-select --install` first and finish Apple's installation dialog. No package manager or third-party downloads are needed after cloning.

```sh
git clone --depth 1 --branch v1.1.2 https://github.com/Andrew2007k/Recall.git
cd Recall
./install.command
```

This compiles for the current Mac, checks the local signature, installs in `~/Applications` and opens Recall. No administrator password is needed. For a noninteractive install, see [AGENTS.md](AGENTS.md). To build without installing, use `./build.command` and open `.build/Recall.app`.

## Study

- **Today** shows due and new cards. Start with 20 new cards a day or change the limit in Settings.
- **Space** reveals the answer. Press **1** for Again, **2** for Hard, **3** for Good or **4** for Easy. **⌘Z** undoes your last rating.
- **Practice → Missed today** revisits forgotten terms without changing your schedule. Star a card with **S** or edit it with **E**.
- Make basic cards, reversed pairs and fill-in-the-blank prompts. Browse by deck, tag or difficulty and see upcoming reviews in Statistics.

## Files and privacy

Import Anki `.apkg` or `.colpkg` packages and UTF-8 CSV, TSV or TXT files. Export a content-only Anki package or use **File → Back Up Library** for a complete `.recall` backup including progress. Backups contain your study material and history. Keep them private.

The library lives in `~/Library/Application Support/RecallCards`. Recall does not sync to AnkiWeb, run add-ons, or execute card scripts. Advanced Anki templates, image occlusion and MathJax may render incompletely. Recall is independent of Anki.

See the [user guide](docs/guide.md) for scheduling, shortcuts, file compatibility and backups.

## Development

Run `./test.command` on a Mac desktop to test storage, import/export, scheduling, undo and native window rendering in temporary libraries. Run `./release.command` to create a universal, locally signed disk image and checksum file in `dist/`. This script does not notarize or upload anything.

The app uses SwiftUI, AppKit, Charts, AVFoundation, system SQLite and libarchive. The bundled [Zstandard decoder](https://github.com/facebook/zstd/tree/v1.5.7/build/single_file_libs) is covered by its [BSD license](Vendor/LICENSE-zstd). The Swift scheduler uses the [FSRS-6 equations and parameters](https://github.com/open-spaced-repetition/py-fsrs/blob/main/fsrs/scheduler.py).
