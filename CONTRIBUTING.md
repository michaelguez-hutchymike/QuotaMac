# Contributing to Quota

Found a bug? [Open an issue](https://github.com/michaelguez-hutchymike/QuotaMac/issues) with your macOS version, Mac architecture, interface language and steps to reproduce it. Remove personal data from screenshots and logs. Never include credentials or session files.

## Making a change

1. Fork the repository and create a branch for your change.
2. Keep English and French interface text together using the existing `tr` helper. Add regression tests to `Tests.swift` where practical.
3. Run `./build.sh --app` on macOS with Xcode installed. Check both panel sizes for layout changes.
4. Open a pull request describing the change and how you tested it. Use sample data for screenshots.

For a live integration check, run the built app’s `Contents/MacOS/Quota` executable with `--test`. It reads your local Codex account twice and prints the results. Keep that output private.
