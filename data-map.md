# M2 data map

## Owns

Nothing. M2 has no server and no database of its own.

## Reads

| Data | From | How |
|---|---|---|
| Each user's papers, details, folders, tags, PDFs, notes, highlights, group libraries | Mendeley (Elsevier), outside the company | Mendeley API, signed in as that user |
| Paper details by DOI or search | Mendeley catalogue | Mendeley API |
| Search results (title, first author, journal, year, DOI, citation count, open access) | Scopus (Elsevier), outside the company | Scopus Search API with each user's own key, entered in M2 and kept only on their tablet; nothing is stored except papers the user adds to Mendeley |
| Full-text PDF of a paper the person adds from a search (Elsevier journals only, when their key or institution token is entitled to it) | Elsevier ScienceDirect, outside the company | Article Retrieval API with the person's own Scopus key; the PDF goes into their Mendeley library |
| Where a free, legal copy of a paper's PDF is (by DOI), as a backup | Unpaywall (a non-profit service), outside the company | Unpaywall API with the app's contact address; only the DOI is sent; the PDF goes into the person's Mendeley library |

## Keeps a copy

| Data | Why |
|---|---|
| The signed-in user's Mendeley library, and the PDFs of folders they tick | On the tablet only, so it can be read and annotated with no connection (on a plane). Changes go back to Mendeley at the next sync; Mendeley stays the master copy. |
| Journal-quality lists (AJG/ABS, VHB) the person imports as CSV | On the tablet only, to show each journal's rating and filter search results by quality. The lists are not part of M2; each person imports their own copy under the publishers' terms. |

## Offers

Nothing.
