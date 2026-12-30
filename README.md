# QuickStudy

Turn scans, PDFs, and pasted notes into a study-ready flashcard deck in minutes. Import a page, let the app draft cards that link back to their source, remove what you don't want, then study what's due each day. Built solo. Version 2.0 is live on the App Store.

[View on the App Store](https://apps.apple.com/us/app/quickstudy-flashcard-tool/id6759993537)

<p>
  <img src="docs/screenshots/today.jpg" alt="Today screen showing a nine card session" width="200">
  <img src="docs/screenshots/review.jpg" alt="Review Cards sheet with drafted flashcards" width="200">
  <img src="docs/screenshots/source.jpg" alt="Source sheet highlighting the passage a card came from" width="200">
  <img src="docs/screenshots/why.jpg" alt="Wrong answer shown beside the right one with an explanation" width="200">
</p>

## Stack

Swift, SwiftUI, Foundation Models, Private Cloud Compute, Claude Haiku, Cloudflare Workers, StoreKit 2, App Attest, VisionKit, PDFKit, Keychain, Swift Testing

## Features

- Scan handwritten notes, pick a photo, import a PDF, or paste text
- On-device flashcard generation using Foundation Models
- Cloud drafting through Private Cloud Compute or Claude Haiku, only after you agree to it
- Optional bring-your-own API key
- Every card links back to the passage it was drafted from
- Draft review: swipe to remove unwanted cards before saving
- Multiple-choice quiz with spaced-repetition scheduling (Leitner-style boxes)
- Session history tracked with streaks and earned Streak Freezes
- Local-first, no account required, sets and sessions saved on-device
- Localized into seven languages, with VoiceOver and Dynamic Type support
- 10 free AI generations per month; QuickStudy Pro (StoreKit 2 subscription) adds 150 cloud generations

## Architecture

Solo project. Studying, quizzes, and editing all work offline. Text only leaves the device for a cloud draft, and only after the user agrees.

**Scan and import pipeline.** VisionKit handles OCR for scanned pages and PDFKit handles PDF text extraction. Before anything goes to the model, the raw text runs through a cleanup pass that trims junk characters, fixes spacing and line breaks, and reshapes it into something the model can work with. For handwriting specifically, I run the image through a `preprocessForHandwriting` step that desaturates, boosts contrast, adjusts exposure, and sharpens using Core Image filters before OCR even starts.

**Card generation.** The cleaned text gets sent to a `LanguageModelSession` from Foundation Models. I'm using structured generation with the `@Generable` macro so the response comes back as a typed `FlashcardSetModel` instead of raw text I'd have to parse. Each card is generated with its own explanation and three AI-generated distractors in a single call, allowing quizzes to build instantly and offline. Generated cards land in a `DraftSet` held in `DraftStore` (persisted, survives crashes) where the user can edit or swipe left to remove unwanted cards before saving.

**Generation engine abstraction.** I built card generation behind a `CardGenerating` protocol with four conforming engines: on-device Foundation Models, Private Cloud Compute, Claude Haiku through a server I run on Cloudflare Workers, and a cloud API using a key the user provides in settings. An engine plan picks the order based on consent, subscription, document length, and what the device supports. The rest of the app calls the same method either way and gets back the same typed response.

**Hosted requests.** Requests to my server are signed with App Attest, and QuickStudy Pro is a StoreKit 2 subscription the server verifies.

**Fallback path.** Not every device supports Foundation Models, and even supported devices can fail from low memory or a generation error. When an engine fails, the plan moves to the next one that can take the draft. The UI shows a clear message about what happened instead of failing silently.

**Draft review.** When cards are saved from a draft, every card enters the study rotation immediately as "scheduled" (using Leitner-style boxes 0–5 with intervals 1/1/3/7/14/30 days). Each card carries a `CardSource` linking back to its source document, page, and paragraph, enabling source pills and "Why?" explanations during quiz review.

**Quiz sessions.** Study runs as a multiple-choice quiz session where each card is due based on its box in the Leitner schedule. Wrong answers move the card back two boxes and show the correct answer alongside a "Why" explanation with the source excerpt. Sessions are recorded as `StudySession` entries, enabling accurate session history and streak calculation.

**Persistence.** Study sets and sessions are persisted as Codable JSON files in the Documents directory (`SavedSets.json`, `PendingDraft.json`), surviving app updates. Non-secret AI preferences use UserDefaults; the API key is stored in Keychain. No accounts.

## Privacy

No accounts and no tracking. Cards are drafted on your iPhone whenever possible, and the app asks before a draft would leave it. Cloud drafts go to Apple's Private Cloud Compute or to the QuickStudy server, which drafts with Anthropic's Claude. If you add your own API key, your text goes to the provider you configure. Usage counts are opt-in, off by default, and never include your notes or cards.

- [Privacy Policy](https://www.quick-study.app/privacy)
- [Support](https://www.quick-study.app/support)
- [Terms of Service](https://www.quick-study.app/terms)

## Requirements

- Xcode 26+
- iOS 26+
- An Apple Intelligence device for on-device drafting

## Setup

```bash
git clone https://github.com/jaidenhenley/QuickStudy.git
```

Open `QuickStudy.xcodeproj` in Xcode and run on a physical device. AI generation features may not work in Simulator. To draft with your own provider, add your API key in the app's settings.

## Developer

Jaiden Henley | [Portfolio](https://jaidenhenley.com) | [LinkedIn](https://www.linkedin.com/in/jaiden-henley) | [jaidenhenleydev@gmail.com](mailto:jaidenhenleydev@gmail.com)
