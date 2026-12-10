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
- Reader: `pdfrx`. Highlights are one box per text line, PDF points, origin bottom-left, which is
  what Mendeley stores (`top_left.y > bottom_right.y`).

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

Release signing and App Store publishing are not set up yet (no release key chosen).

## Not built yet

Group libraries are coded but untested (Brian has none). Sharing a PDF into M2 from another app.
Manual updates only (Brian's choice): friends get a new APK by hand.
