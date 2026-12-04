# Search for Android

A small, fast, quiet native Android browser built with **Kotlin + Jetpack Compose + Android System WebView (`androidx.webkit`)**, engineered for full feature parity with [`Search-iOS`](https://github.com/driceroland/Search-iOS).

## Architecture (Gold-Standard Native Android)

- **100% Native Kotlin + Jetpack Compose** — zero cross-platform bridges, hardware-accelerated `graphicsLayer` gesture animations, isolated `ChromeState` for 120Hz scroll folding without screen-wide recompositions.
- **Android System WebView (Chromium/Blink) + `androidx.webkit`** — uses the system Chromium engine already on every Android phone for instant cold starts, tiny R8-minified APK footprint, native V8/Blink speed, `WebViewCompat.addDocumentStartJavaScript` for zero-flash script injection before first paint, and `ProfileStore` for isolated Private Tabs.
- **Lazy Tab Restoration** — restored tabs keep their title, favicon, JPEG snapshot, and saved WebView back/forward bundle without creating a WebView process until selected.

## Feature Parity with `Search-iOS`

- **One Pill, Gesture-First Navigation** (`ui/Pill.kt`, `ui/BrowserScreen.kt`):
  - Tap to open the lifted address/search **Field** above the keyboard.
  - Drag sideways to walk between tabs with live snapshot peeking (drag past the last tab for a new tab).
  - Swipe up to lift the **Tabs Sheet** (Back morphs into Bookmarks, Pill into New Tab, Tabs into Other Devices).
  - Long-press for the **Held Menu** (Address card, Back/Forward with long-press tab history, Copy, Reload/Stop, Share, Pin, Bookmark, Find on Page, Reader, Hide Elements, per-site Text Size, Paste & Go, Site Settings, Print / Save as PDF, Close Tab).
  - Long-press Back for tab history, long-press Tabs for New Tab / New Private Tab / Close All, long-press `"New tab"` in the Tabs Sheet for New Private Tab & Recently Closed.
  - Smooth scroll-folding into a compact capsule (with constant fixed-element clearance so bottom bars never jump), optional full hide while scrolling, optional inline Reload/Stop and Fire button.
- **Smart Field & Start Page** (`ui/Field.kt`, `data/Address.kt`, `data/Engine.kt`, `data/SiteSearch.kt`, `data/History.kt`):
  - 9 search engines (Google, DuckDuckGo, Bing, Ecosia, Startpage, Kagi, Brave Search, Qwant) + custom `%s` URL template, query editing on search result pages, and live OpenSearch/Qwant suggestions (disabled in private tabs).
  - 16 built-in **Site Search** chips (Reddit, YouTube/`yt`, X, ChatGPT, Claude, Perplexity, Wikipedia/`wiki`, GitHub/`gh`, Stack Overflow/`so`, MDN, region-aware Amazon, Google Maps, IMDb, Spotify, Figma Community) triggered by tap or double-space.
  - Frecency history ranking, inline greyed completion, open-tab `"Switch"` suggestions, bookmark matches, 4-column Bookmarks & Often Visited Start Page, optional swipeable all-bookmarks page, and local Photo Picker Wallpaper.
- **Tabs Sheet & Adaptive Tablet/Foldable Sidebar** (`ui/Sheet.kt`, `ui/Sidebar.kt`):
  - 3 view modes: **Cards** (adaptive grid, swipe left to close), **Large Cards** (horizontal deck, swipe up to close), and **List** (swipe left to close, swipe right to pin).
  - Balanced **Pinned Tabs** rows (max 4 per row, fuller rows first; closing resets to `pinHome`), drag-to-reorder tabs & pins, Private Tabs switcher with native **BiometricPrompt** lock, Recently Closed tabs (up to 20), Close All, and automatic left Sidebar on wide screens (`>= 700dp × 500dp`).
- **Built-in Content Engines**:
  - **Shield** (`engine/Shield.kt`): network-level blocking of 44 third-party ad/tracker domains in `shouldInterceptRequest` + cosmetic CSS hiding (ad slots, Reddit promoted posts, Google search ads) + per-site pause.
  - **YouTubeAds** (`assets/js/youtube_page.js`, `youtube_skipper.js`): document-start ad-schedule stripping, SABR fix, and fallback ad muting.
  - **Reader Mode** (`assets/js/reader.js`): clean article extraction with light/dark serif typography.
  - **Dusk** (`engine/Dusk.kt`, `assets/js/dusk_engine.js`): smart 48px luminance detection + oklch relative-color dark engine for light sites + per-site overrides.
  - **Hide Elements / Zap** (`data/Sites.kt`, `ui/ZapBar.kt`, `ui/SiteSheet.kt`): interactive tap-to-outline element picker with Wider / Narrower / Hide / Undo, persisted per-site CSS rules, and tap-to-peek restoration in Site Settings.
- **Peek, Swipe Anywhere, Downloads, Folder Sync & Android Native**:
  - Long-press any web link for a live scrollable **Peek** card (`ui/Peek.kt`).
  - Optional **Swipe Anywhere** back/forward with floating chevron bubble (`engine/SearchWebView.kt`, `ui/Stage.kt`).
  - In-app **Downloads** to Android MediaStore with circular progress ring button (`data/Downloads.kt`, `ui/DownloadButton.kt`).
  - **Folder Sync** (`data/Sync.kt`) using Android Storage Access Framework in Search's open `SYNC.md` JSON format (compatible with Syncthing / Nextcloud / Drive / Search on Mac) + **Other Devices** tab viewer (`ui/OtherTabsSheet.kt`).
  - Default Browser via `RoleManager.ROLE_BROWSER`, App Launcher Shortcuts (New Tab / New Private Tab), Hardware Keyboard Shortcuts (`Ctrl`/`Meta`, including `Ctrl+Shift+D` Dusk toggle), automatic status-bar & navigation-bar contrast following each page's top/bottom colours, English & French localization (`design/Strings.kt` + `values-fr/strings.xml`), Android Picture-in-Picture & Fullscreen video rotation, Print / Save as PDF, and Predictive Back.

## Building

```bash
./gradlew testDebugUnitTest assembleDebug
./gradlew assembleRelease
```

Install on a connected Android device or emulator:

```bash
adb install -r app/build/outputs/apk/debug/app-debug.apk
```
