# Aside

Aside is a voice journal for iPhone built with SwiftUI and SwiftData. Record or import audio, review transcripts and highlights, browse themes, and ask questions about past entries.

## Run the app

Open [Aside.xcodeproj](Aside.xcodeproj) in Xcode and select an iPhone running iOS 18 or later. The iOS app uses Swift 6 and Apple frameworks. The optional AI backend runs separately on Firebase.

- Choose **Aside (Sample Data)** to explore the interface with temporary entries and sample replies. This scheme needs no API key.
- Choose **Aside** to save recordings and entries. Local recording and playback are free. When the service is configured, opt in to AI in Settings. Five free minutes are included once. Aside Plus includes 300 minutes per monthly subscription period with a separate limit on AI text use.

## Test

Run the tests from the repository root with an installed simulator destination.

```sh
xcodebuild test -project Aside.xcodeproj -scheme Aside \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

The app source lives in `Aside/`. Unit and UI tests live in `AsideTests/` and `AsideUITests/`.


## Release

- [App Store checklist and screenshots](store/README.md)
- [Service setup and production checks](functions/README.md)
- [Subscription economics](store/economics.md) and [offline calculator](store/costs.html)
- [Privacy](docs/privacy.md) and [support](docs/support.md)
