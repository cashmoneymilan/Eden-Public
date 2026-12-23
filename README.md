# Eden

An iPhone diary for food, training and daily routines. This public preview runs on sample data.

[Get the preview](https://github.com/cashmoneymilan/Eden-Public/releases/latest)

## Explore a day

Open **Today**, switch to **Food** and log a meal in the sample diary. Check how the day changes, then edit the entry. The preview starts with sample records so you can explore it without connecting a health account. Use it for evaluation and keep real health information out of the preview and issue reports.

The public project opens the Eden interface with the private service disconnected. It does not include a production server, a personal workbook, Apple Health provisioning, a wearable connection or a paid subscription. Features that depend on those services are outside this preview.

## Build

Open **RelayMockups.xcodeproj** in Xcode with an iOS 26 or newer SDK. Select **RelayMockups** and an iPhone simulator. The project retains its original internal target name. Xcode resolves Swift packages for the local voice engine. Install the Metal Toolchain in Xcode's components settings if the compiler reports it missing.

For a physical device use your own signing team, unique identifiers for the app and its widget, and enable the project setting `LIFE_SIGN`. The preview uses the public build flag, an empty server URL, and a separate app identifier. Keep any private signing or service configuration outside Git.

## Verify the preview

On macOS, run `bash scripts/verify-preview.sh path/to/Eden-iOS-unsigned.ipa`. The check runs the app’s launch decision against the settings in the downloaded IPA. It does not install the app.

## Credits

KokoroSwift and MisakiSwift retain their licenses in Packages. Swift package acknowledgements are in Notices.

## iPhone download

The iOS 26+ IPA is unsigned. It requires your own signing and provisioning before installation. It has been built and archive-checked, but has not been run on a physical device. The source project is the easiest route for Xcode users.

