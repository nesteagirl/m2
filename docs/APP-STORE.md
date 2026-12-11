# M2 Reader: App Store submission pack

Everything needed to submit M2 Reader (bundle `com.agalica.m2`, iPad only) for App Store review, and
why each point is handled the way it is. Text in **boxes** is meant to be pasted into App Store Connect.

## 1. What reviewers check, and where M2 stands

| Apple guideline | What reviewers look for | M2 |
|---|---|---|
| 2.1 App completeness | They must be able to use the app. A sign-in they can't get past is the most common rejection. | **Try with sample papers** on the first screen opens a built-in library with no account. Scopus: a key is supplied in the review notes. |
| 2.3 Accurate metadata | Screenshots and description match the app; no mention of other platforms or pricing. | Screenshots from the iPad build (section 5); description below describes only what M2 does. |
| 2.5.2 No downloaded code | The app must not download or install updates itself. | The self-update code is left out of the iPad build entirely (checked at every release: the store address is not in the binary). |
| 2.5.4 Background modes | Any background mode must be used for its purpose. | "Audio" is declared so **Listen** keeps reading when the screen locks. Mention it in the notes. |
| 4.2 Minimum functionality | More than a website in a wrapper. | Offline library, PDF reader with highlights and notes, read-aloud, two-way sync. |
| 4.8 Sign in with Apple | Required only for apps that use a third-party *social* login for their own accounts. | Not required: M2 signs in to the user's existing Mendeley account to access that service's data (exempt). |
| 5.1.1 Privacy | Privacy policy link in App Store Connect and inside the app; account deletion if the app creates accounts. | Policy: PRIVACY.md (public). In the app: menu → About & privacy, and on the sign-in screen. M2 creates no accounts. |
| 5.1.2 Data use | App Privacy answers must match what the app does. | "Data Not Collected" (section 4). |
| 5.2.1 / 5.2.2 Intellectual property | No other company's logo in the icon or screenshots; no implied endorsement. | New icon without Mendeley's logo. "Mendeley" appears only to say what M2 works with, with a clear "not affiliated" notice in the app and description. |
| Export compliance | Encryption question. | `ITSAppUsesNonExemptEncryption = NO` is set (only standard HTTPS). |
| iPad | Works in all orientations, Split View, no layout breaks. | All four orientations; upright, details open on their own page; tested on the iPad simulators. |

## 2. App information

- **Name:** M2 Reader
- **Subtitle (30 characters):** `Offline papers, notes, audio`
- **Category:** Education (primary), Productivity (secondary)
- **Age rating:** 4+ (no objectionable content; answer "None" to every question)
- **Price:** Free, no in-app purchases
- **Privacy policy URL:** `https://github.com/nesteagirl/m2/blob/main/PRIVACY.md`
- **Support URL:** `https://github.com/nesteagirl/m2/issues` (or a page of your own)
- **Copyright:** `2026 Pacific Licensing Studio Private Limited`

## 3. Description (English, Simplified Chinese, Traditional Chinese)

### English

**Promotional text (170):**
> Read, highlight and listen to your research papers anywhere, even on a plane. Everything syncs back to your Mendeley library when you're online.

**Description:**
> M2 Reader keeps your Mendeley library on your iPad so you can read and work on papers anywhere, with or without a connection.
>
> READ OFFLINE
> • Your whole library, or the folders you choose, with PDFs on the iPad
> • Search titles, authors, notes and the full text of your PDFs
> • Folders with paper counts, tags, favourites, unread papers in bold
>
> ANNOTATE
> • Highlight text and add notes on the page, placed exactly where you put them
> • A note for each paper
> • Swipe to mark as read, archive or delete
>
> LISTEN
> • Hear the abstract or the whole article read aloud by your iPad's own voice
> • Skips page numbers, headers and the reference list; remembers where you stopped
>
> SYNC BACK
> • Changes made offline are sent to your Mendeley library automatically when you're back online
> • Built for patchy connections: no duplicates, no lost notes
>
> FIND NEW PAPERS
> • Search the Mendeley catalogue, or Scopus with your own Elsevier API key, with filters for year, document type, subject, language, open access and more
> • Add a result with one tap; M2 fetches the PDF where it can (with your Scopus key, or a free legal copy)
>
> Also: light and dark mode, adjustable text size, English, 简体中文 and 繁體中文.
>
> Requires a Mendeley account. Try it first with the built-in sample papers, no account needed.
>
> M2 Reader is an independent app. It is not affiliated with or endorsed by Elsevier, Mendeley or Scopus.

**Keywords (100):** `research,papers,PDF,reader,offline,annotate,highlight,notes,academic,thesis,literature,Scopus,citation`

### 简体中文

**推广文本：**
> 随时随地阅读、高亮和收听您的研究文献，在飞机上也可以。联网后，一切自动同步回您的 Mendeley 文献库。

**描述：**
> M2 Reader 把您的 Mendeley 文献库保存在 iPad 上，无论有没有网络，都能随时阅读和处理文献。
>
> 离线阅读：整个文献库或您选择的文件夹，连同 PDF 保存在 iPad 上；可检索标题、作者、笔记和 PDF 全文；文件夹显示文献数量，支持标签、收藏，未读文献以粗体显示。
>
> 批注：在页面上高亮和添加笔记，位置精确；每篇文献可写笔记；滑动即可标为已读、归档或删除。
>
> 朗读：用 iPad 自带的语音朗读摘要或全文，自动跳过页码、页眉和参考文献，并记住上次的位置。
>
> 同步：离线时的修改会在联网后自动同步到您的 Mendeley 文献库；专为不稳定的网络设计，不会重复，不会丢失笔记。
>
> 查找新文献：检索 Mendeley 目录，或使用您自己的 Elsevier API 密钥检索 Scopus，可按年份、文献类型、学科、语言、开放获取等筛选；一键添加，并尽可能自动获取 PDF。
>
> 另有浅色/深色模式、可调文字大小，支持 English、简体中文和繁體中文。
>
> 需要 Mendeley 账号。可先用内置示例文献试用，无需账号。
>
> M2 Reader 是独立应用，与 Elsevier、Mendeley 或 Scopus 无隶属或认可关系。

**关键词：** `文献,论文,PDF,阅读器,离线,批注,高亮,笔记,学术,研究,Scopus,引用`

### 繁體中文

**推廣文字：**
> 隨時隨地閱讀、醒目提示和收聽您的研究文獻，在飛機上也可以。連網後，一切自動同步回您的 Mendeley 文獻庫。

**描述：**
> M2 Reader 把您的 Mendeley 文獻庫保存在 iPad 上，無論有沒有網路，都能隨時閱讀和處理文獻。
>
> 離線閱讀：整個文獻庫或您選擇的資料夾，連同 PDF 保存在 iPad 上；可搜尋標題、作者、筆記和 PDF 全文；資料夾顯示文獻數量，支援標籤、我的最愛，未讀文獻以粗體顯示。
>
> 註記：在頁面上醒目提示和新增筆記，位置精確；每篇文獻可寫筆記；滑動即可標為已讀、歸檔或刪除。
>
> 朗讀：用 iPad 內建的語音朗讀摘要或全文，自動略過頁碼、頁首和參考文獻，並記住上次的位置。
>
> 同步：離線時的修改會在連網後自動同步到您的 Mendeley 文獻庫；專為不穩定的網路設計，不會重複，不會遺失筆記。
>
> 尋找新文獻：搜尋 Mendeley 目錄，或使用您自己的 Elsevier API 金鑰搜尋 Scopus，可依年份、文獻類型、學科、語言、開放取用等篩選；一鍵新增，並盡可能自動取得 PDF。
>
> 另有淺色／深色模式、可調文字大小，支援 English、简体中文和繁體中文。
>
> 需要 Mendeley 帳號。可先用內建範例文獻試用，無需帳號。
>
> M2 Reader 是獨立應用程式，與 Elsevier、Mendeley 或 Scopus 無隸屬或認可關係。

**關鍵字：** `文獻,論文,PDF,閱讀器,離線,註記,醒目提示,筆記,學術,研究,Scopus,引用`

## 4. App Privacy ("nutrition label")

Answer **"No, we do not collect data from this app."** Reasons (keep for any reviewer question):

- The developer has no server, analytics, ads or tracking, and never receives user data.
- Data the user syncs goes from the device straight to the user's own Mendeley account (their service, their account), and Scopus/Unpaywall requests carry only search words or DOIs. Apple counts as "collected" data that is sent off the device where the developer or its partners can access it; none of this is accessible to the developer.
- Read-aloud runs on the device.

Tracking: **No.**

## 5. Screenshots (iPad 13-inch, 2064 × 2752)

Taken from the iPad Pro 13-inch simulator in the sample library (no personal data):
1. Library with folders and papers (light)
2. Reader with a highlight
3. Listen playing the abstract
4. Scopus search with filters
5. Library in dark mode, Chinese

## 6. Notes for the reviewer (App Review Information)

**Sign-in required:** No (uncheck), because the sample library needs no account.

**Notes:**
> M2 Reader is an offline reader and annotator for a user's own Mendeley reference library (Mendeley is Elsevier's free reference manager).
>
> HOW TO REVIEW WITHOUT AN ACCOUNT: on the first screen, tap "Try with sample papers". This opens a built-in library of three sample papers (written for M2) with a folder, tags, a highlight and a note. You can open the PDFs (Read), highlight text (long-press and drag), add notes, tap Listen to hear the abstract (or Listen in the reader for the whole article), swipe papers left/right, and switch Appearance & language in the ⋯ menu. Nothing is sent anywhere in the sample library. "Leave sample library" returns to the sign-in screen.
>
> SCOPUS SEARCH (optional feature): users enter their own Elsevier API key (menu ⋯ → Scopus key). For review you can use this key: [PASTE SCOPUS KEY HERE]. Then choose "Scopus" in the search box, type for example "market entry", and press Enter. Adding a result to the sample library works too.
>
> BACKGROUND AUDIO: the "audio" background mode lets Listen continue reading aloud when the screen locks.
>
> M2 collects no data; it talks directly to Mendeley, Elsevier and Unpaywall from the device. It is an independent app, not affiliated with Elsevier or Mendeley.

**Contact:** Brian Lee, [email], [phone]

## 7. Before pressing "Submit for Review"

1. Replace `[contact email]` in PRIVACY.md and push.
2. Paste your Scopus key into the review notes (only Apple sees it).
3. Upload the screenshots from section 5.
4. Choose the latest build under "Build".
