# M2 — offline Mendeley reader for Android tablets

Agreed with Brian, 2026-12-11.

## Purpose
Replace the withdrawn Mendeley mobile app. Read and annotate papers from your own Mendeley
library on an Android tablet with no internet (e.g. on a plane); everything syncs back to
Mendeley when online. iOS later from the same code.

## Users and distribution
- Multiple users (Brian and friends). Each signs in with **their own Mendeley account**.
- No M2 server, no M2 accounts, no UnifiedLogin. Mendeley is the only cloud store.
- Shipped as an APK sent to friends, and published on Brian's App Store. Updates are manual (no in-app update check).
- Android **tablets only**. Languages: English, Simplified Chinese, Traditional Chinese.

## Features (first version)
- **Library:** personal library and **group libraries**, with folders, tags, read/unread, favourites.
- **Offline:** the user ticks folders to keep offline; their papers, PDFs and notes are downloaded.
- **Reading:** PDF reader, highlights in several colours, typed notes, night mode,
  search within a paper and across all downloaded papers.
- **No handwriting** (Mendeley can't store it).
- **Edit offline, synced later:** folders and tags, read/favourite, paper details, delete (with confirmation).
- **Add papers:** PDF from the tablet or shared from another app (works offline, details looked up once online),
  by DOI, or by online search.
- **Citations:** copy a formatted citation in a chosen style; export BibTeX / RIS.
- **Notebook:** dropped if the Mendeley API can't sync it.

## Sync rules
- Highlights and notes from both sides are always kept.
- If the same note was changed both in Mendeley and on the tablet, both are kept as **two separate notes**.

## Tech
- Flutter (same as the company's other mobile apps; iOS later from one codebase).
- PDF: pdfrx (free, PDFium-based) with an M2 highlight/note layer.
- On-device store: SQLite with full-text search, as an offline copy of data Mendeley owns.
- Mendeley API (OAuth 2.0) using Brian's existing developer registration.
- Paper lookup: Mendeley catalogue / CrossRef (DOI, search).
- Citations: CSL style files with a citation formatter.

## Departures from company standards (Brian's decisions)
- No UnifiedLogin: users sign in with Mendeley.
- SQLite on the device: an offline cache only; Mendeley holds the master copy.

## Step 0: test before building
Against a real library, confirm the API can: download PDFs, read/create/update highlights and notes,
list group libraries, edit folders/tags/details, and keep users signed in for weeks
(token refresh). Also check whether the Notebook is reachable.

### Results 2026-12-11 (read-only, Brian's library)
- Works: sign-in (redirect http://localhost:5050/oauth), staying signed in, paper list (64) with tags/folders/
  read/starred/details, folders (7), PDF download (58 files), catalogue search, DOI lookup.
- PDF download: Mendeley redirects to a storage link; the sign-in header must NOT be sent on that second request.
- Every request must carry an M2 User-Agent, or Mendeley's firewall blocks it.
- Notebook: no API endpoint, so it's dropped as agreed.
- Library has 64 general notes (one per paper) and no highlights, so reading highlights is still unproven.
- Not yet tested: anything that writes (highlights, notes, edits, delete), group libraries (Brian has none).

### Results 2026-12-11 (write tests on a throwaway paper, since deleted)
- Create paper, upload PDF, coloured highlights, page notes, general note, edits, tags, read/starred,
  folders, trash, delete: all work. Changed-since queries work.

## Build status (2026-12-11)
First working version on the tablet emulator, tested against Brian's real library (read-only for his
papers; writes only on a test paper that was then deleted): sign-in, library with folders/tags/
favourites/unread/trash, details and editing, PDF reader with highlights (5 colours, one box per line),
page notes, night mode, search in paper, full-text search across downloaded papers, offline folders,
import PDF / add by DOI / online search, citations (APA, Harvard, Vancouver, IEEE, Chicago, MLA,
BibTeX, RIS), offline edits synced on reconnect, edit-clash kept as two notes, English and both
Chinese scripts.
Not yet: release signing and App Store publish, group libraries (untested, no groups), sharing a PDF
into M2 from another app.
