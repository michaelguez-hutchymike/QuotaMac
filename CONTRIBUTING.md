# Contributing to Quota

Found a bug? [Open an issue](https://github.com/michaelguez-hutchymike/QuotaMac/issues) with your macOS version, Mac architecture, interface language and steps to reproduce it. Remove personal data from screenshots and logs. Never include credentials or session files.

## Making a change

1. Fork the repository and create a branch for your change.
2. Keep English and French interface text together using the existing `tr` helper. Add regression tests to `Tests.swift` where practical.
3. Run `./build.sh --app` on macOS with Xcode installed. Check both panel sizes for layout changes.
4. Open a pull request describing the change and how you tested it. Use sample data for screenshots.

For a live integration check, run the built app’s `Contents/MacOS/Quota` executable with `--test`. It reads your local Codex account twice and prints the results. Keep that output private.

## Release checklist

Increment both version numbers in Info.plist. Use a strictly increasing integer for CFBundleVersion. Forks distributing their own builds must use their own bundle identifier, feed URL, release URLs and Sparkle key pair.

1. Set QUOTA_SIGN_IDENTITY to the Developer ID Application identity and run `./build.sh --app`. Package the resulting app, the guides and the license in the release DMG.
2. Sign the DMG with Developer ID, notarize it and staple the ticket. Verify the app and DMG with Gatekeeper.
3. Set SPARKLE_BIN to the absolute path of the pinned Sparkle release’s bin folder. Run `Tools/publish-feed.sh /absolute/path/to/Quota-X.Y.dmg` on the signing Mac. The script uses the Keychain account matching the bundle identifier. Keep the private key in the Keychain.
4. Verify the signed appcast against a test host, publish the exact DMG under the versioned URL and make the matching appcast available on main. Check the public download and run the update check again. Changing either file after signing invalidates the signature.
