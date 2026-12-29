# Eden

An iPhone diary for meals, movement and goals. This is an experimental build. Test with non-sensitive entries first. The original [v0.1.0 download](https://github.com/cashmoneymilan/Eden-Public/releases/tag/v0.1.0) is a separate sample-only preview.

## Start a diary

Choose **Start my diary**, pick a first goal or skip setup, then log a meal in Food. Reopen Eden to check the entry. **Explore with sample data** uses a separate temporary diary. Existing sample records are not migrated. Keep your own backup before changing builds. Uninstalling the app can remove local entries.

## Connections

- Apple Health is optional. Grant read access for the measurements you want. In Settings → Apple Health select which categories to export and tap Save. This sends existing entries in those categories. Changes are not continuously synchronized. Deleting a diary entry does not remove a prior Health export.
- Choose ChatGPT and sign in with an eligible account, or use AI provider settings for Claude, Gemini or a custom HTTPS OpenAI-compatible base URL. Supply your own model ID and credentials. Provider fees may apply. Keys are stored in the device Keychain. Changing the selection leaves existing Keychain entries intact.
- The chosen service can receive your question, relevant memories, context and tool results. Only allow a service you trust. Photos require a separate opt-in. Check all portions before saving. If a provider is unavailable, text requests can use Apple Intelligence on supported phones. Logging and local charts work without a model.
- Barcode lookup uses labels you enter on this phone. Check each label. Automatic memory currently recognizes a limited set of routine and preference phrases. Review saved notes in Settings.
- Direct WHOOP import requires a separately configured broker. It imports recent scored recoveries on demand. See [broker setup](WhoopBroker/README.md).

## Test status

Seven diary tests passed on a development-signed iPhone build installed alongside the original Eden. The preview uses its own app ID and eden-preview:// links. Apple Health is shared across authorized apps. Leave exports disabled to keep sample testing out of Health. Live exports and AI connections remain unverified. No public TestFlight invitation is available yet. For sideloading, an unsigned IPA requires signing with a compatible provisioning profile, including HealthKit. An installer that removes the entitlement can break Health access. Prefer building with Xcode until device checks are complete. Keep credentials, personal logs and images out of bug reports.

## Build

Open **RelayMockups.xcodeproj** in Xcode with an iOS 26 or newer SDK. Select **RelayMockups** and an iPhone simulator. The project retains its original internal target name. Xcode resolves Swift packages for the local voice engine. Install the Metal Toolchain in Xcode's components settings if the compiler reports it missing.

For a physical device use your own signing team, unique identifiers for the app and its widget, and enable the project setting `LIFE_SIGN`. The preview uses the public build flag, an empty server URL, and a separate app identifier. Keep any private signing or service configuration outside Git.

## Verification

Run the RelayMockups scheme tests on an iPhone simulator and the Node tests under WhoopBroker. The package check in scripts/verify-preview.sh only verifies build settings. It cannot confirm installation or connectivity.

## License

Original Eden code is available under [MIT](LICENSE). The Eden name, icons and branding are excluded. Third-party software and model assets retain their own terms. See Notices and the licenses under Packages.
