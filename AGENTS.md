# Installing Recall on a Mac

When asked to install Recall, use the tagged source on macOS 15 or later. Use the current checkout if it is already the requested version. Otherwise clone into a new directory. The app runs offline after installation.

1. Check `sw_vers -productVersion`, `xcrun --find swiftc` and `xcrun --find clang`. If the tools are missing, use `xcode-select --install` and let the Mac owner finish the Apple dialog.
2. Check for existing copies in `/Applications` and `~/Applications`. Avoid duplicate installations. If Recall is open, let the owner finish studying and quit before an update. Preserve the library at `~/Library/Application Support/RecallCards`.
3. For a new install, run these commands from a writable folder.

```sh
git clone --depth 1 --branch v1.1.2 https://github.com/Andrew2007k/Recall.git
cd Recall
RECALL_NO_OPEN=1 ./install.command
codesign --verify --strict "$HOME/Applications/Recall.app"
plutil -extract CFBundleShortVersionString raw "$HOME/Applications/Recall.app/Contents/Info.plist"
```

4. Expect version 1.1.2. Open the verified app with `open "$HOME/Applications/Recall.app"` unless the owner prefers to launch it later. Report the installed path and version. A new library starts empty.

The installer uses the current CPU architecture and local ad-hoc signing. It does not require sudo. To update an existing system-wide copy, use the release image and Finder with the owner's permission. Do not disable Gatekeeper, strip quarantine attributes, or approve security dialogs on someone else's behalf. If the owner needs a first-launch exception for a trusted download, see [Apple’s guide](https://support.apple.com/en-us/102445).

## Development

Use `./build.command` for a local build and `./test.command` for isolated tests. Keep all user decks, media, credentials, private keys, app bundles and local databases out of Git. The synthetic sample in `Examples/` is sufficient for the test suite.
