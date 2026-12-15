# Aside

Aside is a voice journal for iPhone built with SwiftUI and SwiftData. Record or import audio, review transcripts and highlights, browse themes, and ask questions about past entries.

## Run the app

Open [Aside.xcodeproj](Aside.xcodeproj) in Xcode and select an iPhone running iOS 18 or later. The project uses Swift 6 and has no third-party dependencies.

- Choose **Aside (Sample Data)** to explore the interface with temporary entries and sample replies. This scheme needs no API key.
- Choose **Aside** to save recordings and entries. Add your OpenAI API key in Settings to enable transcription and analysis.

## Test

Run the tests from the repository root with an installed simulator destination.

```sh
xcodebuild test -project Aside.xcodeproj -scheme Aside \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

The app source lives in `Aside/`. Unit and UI tests live in `AsideTests/` and `AsideUITests/`.
