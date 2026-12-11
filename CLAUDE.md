# M2: offline Mendeley reader for Android tablets

Flutter, one codebase (Android tablets first, iOS later). Agreed spec and decisions: `SPEC.md`.
No server of its own: each person signs in with their own Mendeley account and the app talks
straight to the Mendeley API. No UnifiedLogin (Brian's decision).

## How it works

- `lib/data/db.dart`: everything on the tablet (SQLite, bundled with the `sqlite3` package, with
  full-text search of downloaded PDFs). Screens only read this. Papers and notes are kept in
  Mendeley's own JSON shape.
- `lib/data/library.dart`: every change the person makes. Applied locally at once and queued in the
  outbox. Offline-created items get `local-…` ids, replaced when Mendeley creates them.
- `lib/data/sync.dart`: push the outbox in order, then pull everything (full fetch; libraries are
  small), then download PDFs of ticked folders and index their text. Runs at start, when the
  connection comes back, 5 seconds after a change, and on "Sync now".
- A note changed both in Mendeley and on the tablet is kept as two notes (Brian's rule).
- Positions: Mendeley stores PDF user-space points (full-page origin, y up); the reader measures
  from the visible (crop) area. `lib/data/page_geometry.dart` is the only place that converts;
  never draw or save a position without it. A note is anchored by its `top_left` point and drawn
  centred on it (same as Zotero's Mendeley importer). Verified 12/11/2026 on normal, cropped,
  rotated and shifted-origin pages to within 0.5 pt both ways.

## Mendeley API facts learned the hard way

- Every request needs a User-Agent, or Cloudflare blocks it (error 1010).
- PDF download: `/files/{id}` redirects to S3; do **not** send the bearer token on the redirect.
- Page size: annotations accept at most 200 per page.
- Trashed papers appear under `/trash`, not under `deleted_since`.
- Highlights and page notes need the PDF's `filehash` as Mendeley reports it.
- The Notebook is not in the API (dropped, per spec).
- Redirect registered on dev.mendeley.com: `http://localhost:5050/oauth`. The app's sign-in web view
  catches that address; nothing listens on the port.

## Building

The Mendeley app ID and key are read at build time from Brian's Dropbox and never written into the
project:

```powershell
$id  = (Get-Content "$env:USERPROFILE\Dropbox\mendeleyid.txt").Trim()
$key = (Get-Content "$env:USERPROFILE\Dropbox\mendeley.txt").Trim()
C:\Win\flutter\bin\flutter.bat build apk --release --dart-define=M2_CLIENT_ID=$id --dart-define=M2_CLIENT_SECRET=$key
```

Test builds may add `--dart-define=M2_DEV_REFRESH_TOKEN=…` to start signed in on the emulator
(ignored in release builds). Emulator: `M2_Tablet` (Pixel Tablet, Android 36.1).

Release key: `Dropbox\Development\Keys\m2-release.jks` with `m2-release.key.properties`; copy the
latter to `android/key.properties` (git ignores it). Release builds refuse to fall back to a debug key.
Raise `version:` in `pubspec.yaml` (both parts) before each publish, then:

```powershell
$appstore = "$env:USERPROFILE\Development\AppStore\tools\appstore.ps1"
& $appstore publish .\build\app\outputs\flutter-apk\app-release.apk -Changelog "What changed"
```

Package `com.agalica.m2`; 1.0.0 to 1.0.16 published 12/11/2026 (admins only until Brian picks who has it).

Group libraries: tested 12/11/2026 with integration_test/group_test.dart against a private test group
("M2 TEST group - safe to delete", deleted afterwards: recreate it with one paper and PDF to rerun); adding a paper while a group is shown puts it in that group.

## Updates and text size

- From 1.0.3, M2 checks the Agalica App Store each time it opens or comes to the front (no sign-in),
  downloads a newer version, checks its fingerprint and opens Android's installer (Android always asks
  to confirm; the first time it also asks to allow installs from M2). Offline it does nothing.
- Text size (menu): one slider for the paper list and screens, 80-160 % on top of the tablet's own setting, kept on the tablet. PDFs are zoomed with two fingers (the article-page zoom setting was removed at Brian's request).

## Scopus search

- The main search box fills the top bar, with a choice in front of it (icon only when space is tight): My library (filters as you type), Mendeley catalogue or Scopus (search on Enter; results replace the paper list). The + button only imports PDFs and adds by DOI. Each person enters their own Elsevier key (menu → Scopus key),
  kept in the tablet's secure storage. Brian's key is in Dropbox\Development\Keys\scopus-key.txt (also ~/.secrets/scopus-key.txt); it works without an
  institution token, gives the STANDARD view only (no abstracts) and no filter counts (facets refused).
- Filters (years, document type, subject area, source type, language, open access, final versions, journal,
  author, affiliation, country, keyword, funder) and sort are added to the Scopus query and remembered on the
  tablet. Adding a result with a DOI lets Mendeley fill in the full details.
- Tested with integration_test/scopus_test.dart (pass --dart-define=M2_TEST_SCOPUS_KEY=…); totals match a
  direct Scopus query.

## Not built yet

Sharing a PDF into M2 from another app.


Side panel: hidden or shown by the slim tab halfway down the line between the panel and the papers, or a
left swipe on the panel; remembered on the tablet. Upright tablet: the panel takes 40 % of the width. Folders
show how many papers they hold, including all subfolders (each paper counted once).

Paper list swipes: right = read/unread (a long swipe does it at once); left = Archive (files it in the
Archive folder and takes it out of the folder being viewed; the first time it uses a top-level folder named
Archive/归档/歸檔 if there is one, otherwise makes one, then remembers it by id) or Delete (for good, after
asking). Archive is not offered in group or Trash views. Tested with integration_test/swipe_test.dart.

## Offline and patchy connections

- Changes made offline wait on the tablet and are sent by themselves when the connection is back; while any
  are waiting after a failed try, sync retries every 20 seconds.
- A create (paper, folder, note or highlight, PDF) whose answer was lost is looked up in Mendeley before
  being sent again, so nothing is made twice. Note edits remember the texts already sent, so a late or lost
  answer is not mistaken for an edit made elsewhere. Writes that get no answer in 45 s are cut off so they
  cannot land later.
- integration_test/offline_test.dart covers airplane mode, Wi-Fi and data off, a connection switching on
  and off every 3 s, and lost answers. It needs the computer to switch the emulator's network when the test
  prints "M2TEST NET n mode" (airplane / none / on / flap) and to turn it on "M2TEST ROT n 0|1" (swipe
  test): adb shell cmd connectivity airplane-mode enable|disable, svc wifi / svc data enable|disable,
  settings put system user_rotation 0|1.

Whole library offline by default (every PDF downloaded); untick "Whole library" on the Offline reading screen to pick folders instead.
Unread papers: heavy title; read titles are plain and grey (no dot, Brian 12/11/2026).

Listen: the Listen button on paper details reads the abstract; the Listen button in the reader reads the whole article: the tablet's own speech engine reads it aloud (Google's on Android, chosen when installed; Apple's on iOS). Nothing is sent anywhere, so it works offline once the voices are on the tablet; whole articles need the PDF on the tablet, and the reference list is skipped. Remembers where it stopped per paper; speed 0.75-2x. Chinese text gets a Chinese voice. Tested with integration_test/listen_test.dart.

Abstract on the details page has its own A−/A+ buttons (80-240 %, kept on the tablet), on top of the app text size. Tested with integration_test/abstract_test.dart.

App icon: Dropbox\Development\Icons\M2_reader_icons (no Mendeley branding, for App Review); the iOS 1024 icon is trimmed 60 px per side so its own rounded corners do not show inside Apple's mask.

Sync button: green cloud with a tick when everything is synced.

Scopus key window: optional InstToken; 'Save and check' tests what the key may do (full = abstracts via COMPLETE view, basic, refused, offline), remembered on the tablet; searches use the COMPLETE view (with abstracts) only when allowed.
iPad (App Store Connect name "M2 Reader", bundle com.agalica.m2, iPad only): on the MacBook (brian@10.188.10.33) run ~/Desktop/release-ipad-m2.sh, which works over SSH with nothing from Brian. It builds with ENABLE_SELF_UPDATE=false, signs with the "Apple Development: Created via API" certificate (expires 12/11/2027) kept in its own keychain (m2-build, password in ~/Desktop/Development/Keys/m2-build; Apple's WWDR intermediate certificates are imported there too, or signing fails with "unable to build chain"), and Apple signs for distribution and uploads using the Admin API key "M2 builds" (XSVXNDV3BT; .p8 in Dropbox\Development\Keys). Git on the Mac cannot reach GitHub over SSH: send code with a git bundle from this PC. Raise the build number in pubspec.yaml before each upload. Xcode 27 is needed for uploads from April 2027. First TestFlight build: 1.0.14 (15), 12/11/2026; 1.0.15 (16) was the first fully hands-off release.

Layout: the details column shows beside the list only on a sideways tablet and only if the list keeps 300 points; upright (and large iPads upright) details open on their own page.

Journal rankings (menu → Journal rankings): the person imports AJG (ABS) and/or VHB lists as CSV; title/ISSN/rating columns and the kind are detected; one scale 1-4* (VHB D-A+). Ratings show on Scopus/catalogue results and paper details; the "Rated N+" filter applies to loaded results. Test files (a VHB Marketing area list converted to CSV, and an illustrative AJG-style sample) are in Dropbox\Development\M2-test-data, never in the public repo; integration_test/rankings_test.dart reads them from the device's /data/local/tmp.
PDFs for added papers: Elsevier full text with the Scopus key (+InstToken; Brian's basic key is refused full text, AUTHENTICATION_ERROR, so it needs an institution token), then Unpaywall (contact address from --dart-define=M2_UNPAYWALL_EMAIL, read at build time from Keys\m2-unpaywall-email.txt, which Brian creates).
Demo mode ("Try with sample papers"): three sample papers written for M2 (assets/demo), nothing queued or synced; for App Review and trying M2 without an account.
App Store submission pack: docs/APP-STORE.md, PRIVACY.md (public), docs/store-screenshots.

App Store: 1.0.16 (17) submitted for review 12/12/2026 (manual release after approval). Store texts in docs/APP-STORE.md.

Themes: labels on highlighted passages. Mendeley keeps no text on highlights, so a passage's themes and comment live in a small note pinned at the highlight's start, "[Theme: X] [Theme: Y] comment" (lib/services/themes.dart); themes are also added as paper tags. Side panel THEMES lists them with counts; a theme shows every passage with its quote (read from the PDF), comment and citation; tap opens the PDF at that page.
Archive reasons: archiving asks "Why?" (one tap on earlier reasons, type a new one, or Skip); kept as the tag "Archived: <reason>"; the Tags list shows counts.
Find duplicates (menu): same DOI, or same title and year; unwanted copies go to the Trash, never deleted outright.
Tested with integration_test/themes_test.dart (sample library).

Shared search log (M2 + Claude Code): a library entry titled "Search log" with the tag "search-log" (found by that tag, id remembered); its Notes get one line per search: "• YYYY-MM-DD HH:MM | M2 | Scopus | <full Scopus query incl. filters> | sort: <x> | N results". Papers added from a search get "Found: YYYY-MM-DD HH:MM | M2 | Scopus | <query> | 3rd of N" at the top of their Notes (lib/services/search_log.dart). Claude Code writes the same format with "Claude Code" as the tool. Not used in the sample library. Tested with integration_test/search_log_test.dart.
