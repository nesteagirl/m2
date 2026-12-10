# M2 data map

## Owns

Nothing. M2 has no server and no database of its own.

## Reads

| Data | From | How |
|---|---|---|
| Each user's papers, details, folders, tags, PDFs, notes, highlights, group libraries | Mendeley (Elsevier), outside the company | Mendeley API, signed in as that user |
| Paper details by DOI or search | Mendeley catalogue | Mendeley API |
| Search results (title, first author, journal, year, DOI, citation count, open access) | Scopus (Elsevier), outside the company | Scopus Search API with each user's own key, entered in M2 and kept only on their tablet; nothing is stored except papers the user adds to Mendeley |

## Keeps a copy

| Data | Why |
|---|---|
| The signed-in user's Mendeley library, and the PDFs of folders they tick | On the tablet only, so it can be read and annotated with no connection (on a plane). Changes go back to Mendeley at the next sync; Mendeley stays the master copy. |

## Offers

Nothing.
