# Memo (Native SwiftUI iOS Client for Blinko)

A lightweight, pure native SwiftUI iOS client for self-hosted [Blinko](https://github.com/blinkospace/blinko) (`v1.8+`).

## Features

- **Blinko & Diary Feeds**: Dedicated tabs for quick memos (`type: 0`) and long-form diaries (`type: 1`) with pull-to-refresh, infinite scroll, swipe-to-pin/archive/trash, and Markdown rendering.
- **Native Composer**: Distraction-free editor with multi-image photo picker (auto-resized JPEG upload), quick `#tag` insertion, and one-tap Blinko AI Auto-Tag (`/api/trpc/ai.autoTag`).
- **Explore & Search**: Debounced full-text search across memos and diaries, tag filter chips, and archived view.
- **Private Media Support**: Authenticated image loading (`Authorization: Bearer <token>`) with in-memory & disk caching and fullscreen preview.
- **Zero Third-Party Dependencies**: Pure SwiftUI + Foundation + PhotosUI + Security (Keychain).

## Build Unsigned `.ipa`

Push to `main` or trigger **Actions → iOS Unsigned IPA** manually to build `memo-1.0.0-<sha>-unsigned.ipa` on GitHub-hosted `macos-latest`.
