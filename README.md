# Aside

Aside is a voice journal for iPhone built with SwiftUI and SwiftData. Record or import audio, review transcripts and highlights, browse themes, and ask questions about past entries.

## Run the app

Open [native/Journal.xcodeproj](native/Journal.xcodeproj) in Xcode and select an iPhone running iOS 18 or later. The project uses Swift 6 and has no third-party dependencies.

- Choose **Journal (Sample Data)** to explore the interface with temporary entries and sample replies. This scheme needs no API key.
- Choose **Journal** to save recordings and entries. Add your OpenAI API key in Settings to enable transcription and analysis.

## Test

Run the tests from the repository root with an installed simulator destination.

```sh
xcodebuild test -project native/Journal.xcodeproj -scheme Journal \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro'
```

The app source lives in `native/Journal/`. Unit and UI tests live in `native/JournalTests/` and `native/JournalUITests/`.
