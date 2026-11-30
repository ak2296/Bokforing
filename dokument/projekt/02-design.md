# 02 – Design document

Baseline: release `v2026.11.13i`, database version 9. Updated 2026-11-17 for release `v2026.11.17e` (activation order, report tabs, guide reader) and the key app `Quee Nycklar` (build 6).

## 1. Overview

Quee is a Flutter app (Dart SDK ^3.9) for Android. It has no server. The app reads a photographed or imported document on the device, proposes structured data, the user confirms it, and the data is stored in a local SQLite database. Reports, SIE files and backups are produced from that database.

About 21 000 lines of Dart in `lib/` (127 files) and about 4 700 lines in `test/` (37 files).

## 2. Architecture

```mermaid
flowchart TB
  subgraph UI["lib/ui – screens and widgets"]
    shell[Shell: 5 tabs, swipe, tour]
    pages[Översikt · Försäljning · Utgifter · Rapporter · Skanna]
    review[Review pages: invoice · Z · online · payslip]
    scan[Camera · crop · scan flow]
    settings[Settings pages · lock · setup wizard]
  end
  subgraph APP["lib/app – state"]
    ctrl[AppController: repo, theme, tour, change events]
    lock[PinLock · biometric]
    keys[SettingsKeys]
  end
  subgraph DOMAIN["lib/domain – pure Dart rules"]
    money[Money · VAT · dates]
    parsers[Parsers: invoice · Z · online · payslip · bank]
    reports[Reports · result · comparison · tax estimate]
    validate[AccountingValidationEngine]
  end
  subgraph DATA["lib/data"]
    repo[Repository – only writer]
    db[(SQLite v9)]
    storage[Image storage]
  end
  subgraph SERV["Services"]
    ocr[ocr: ML Kit text recognition]
    img[imaging: preprocess, merge]
    ai[ai: optional Gemini client]
    exp[export: PDF · CSV · SIE · backup]
    note[notify: reminders]
  end
  UI --> APP
  UI --> DOMAIN
  APP --> DATA
  UI --> SERV
  SERV --> DOMAIN
  DATA --> db
  DATA --> storage
  repo --> DOMAIN
```

**Dependency rule.** `domain` depends on nothing in the app (plain Dart, easy to test and to move to iOS later). `data` depends on `domain`. `ui` depends on everything below it. The `Repository` is the only code that writes to the database.

### 2.1 Modules

| Folder | Contents | Notes |
|---|---|---|
| `lib/domain` (27 files) | `money`, `vat`, `dates`, `models`, `validation`, `reports`, `result_report`, `comparison`, `tax_estimate`, `cost_types`, `license`, `classifier`, `document_parser`, `invoice_parser`, `z_report_parser`, `payslip_parser`, `online_parser`, `payment_detector`, `supplier_hints`, `bank_matcher`, `bank_statement`, `slip_code_line`, `text_patterns`, `text_merge`, `ocr_models`, `invoice_filter`, `category_templates` | No Flutter imports. All money rules and report maths live here. |
| `lib/data` (3) | `database.dart` (schema and upgrades), `repository.dart` (all reads and writes, audit log; one mixin per subject in `repository/`), `storage.dart` (image files) | Schema version 9 with step-wise `onUpgrade`. The two parsers and `models.dart` are also split into part files (`domain/invoice/`, `domain/z_report/`, `domain/models/`) without changing their interfaces. |
| `lib/app` (5) | `app_controller` (repository, theme mode, tour request, update check, change notifications), `app_update` (read the latest release, download, install), `pin_lock`, `biometric`, `settings_keys` | `AppScope` is an inherited notifier. |
| `lib/ocr` (1), `lib/imaging` (1) | ML Kit text recognition; preprocessing and quality checks | Device only. |
| `lib/ai` (2) | Optional Gemini client and result parsing | Off by default, user's own key, asks every time. |
| `lib/export` (5) | `monthly_pdf`, `table_export`, `sie_export`, `backup`, `auto_backup` | PDF through `pdf`/`printing`, SIE type 4, encrypted backup. |
| `lib/notify` (1) | Local reminders | Rebuilt on every data change. |
| `lib/ui` (50) | Screens in `ui/`, plus `lock/`, `reports/`, `review/`, `scan/`, `settings/`, `widgets/` | See 2.3. |

### 2.2 Technology

| Area | Choice | Why |
|---|---|---|
| Framework | Flutter (Dart ^3.9) | One codebase, Android first, iPhone later. |
| Database | `sqflite` | Small, local, no server. `sqflite_common_ffi` for tests on the build machine. |
| OCR | `google_mlkit_text_recognition` | On-device, free, no network. |
| Secure storage | `flutter_secure_storage` | PIN data, backup password, API key. |
| Biometrics | `local_auth` (needs `FlutterFragmentActivity`; patched in CI) | Fingerprint as an opt-in shortcut. |
| Backup | `cryptography`, `saf_util`, `saf_stream` | Encrypted file in a user-chosen folder (Storage Access Framework). |
| Documents | `pdf`, `printing`, `file_picker`, `share_plus`, `open_filex`, `receive_sharing_intent` | Export, import and share. |
| Reminders | `flutter_local_notifications`, `timezone` | Local, no internet. |
| Theme | Own `AppTheme` with light and dark palettes | See 5. |

### 2.3 UI structure

- `Shell` holds five destinations: Översikt, Försäljning, Skanna, Utgifter, Rapporter. A `PageView` lets the user swipe between the four data pages; Skanna is opened only from the bar. Pages are kept alive while swiped away.
- The bottom bar is a floating pill; `extendBody: true` lets pages scroll behind it, so every list reserves 112 px at the bottom.
- Review pages (`ui/review`) are the single place where extracted data becomes a record. Each has an "existing" mode for editing.
- `Reloading<T>` is the common loader: it reloads when `AppController.revision` changes (after any save, edit or delete).
- First-run tour: `ui/tour.dart` draws a dimmed overlay with a hole over a `GlobalKey` target and a text box.
- A tap on a tab makes a soft round flash that opens where the finger touched and fades out. `_FlashLayer` in `shell.dart` draws it in the page area, so it shows above the cards and below the bar; the tabs themselves have no ink splash.
- Rapporter (`ui/reports/reports_page.dart`): one `_ReportTabBar` with five tabs (Månad, År, Jämför, Bokslut, Redovisning) whose widths follow the labels. The period (`ReportPeriod`) is held by the page and shared by Resultat, Balans and Redovisning through `ResultView(mode: resultat | balans | redovisning)`, which loads one `_Data` for all three.
- `weekCards` (`ui/widgets/ledger_parts.dart`) is the one fold-out week list used by Försäljning and Utgifter.
- The user guide is read from `assets/guide/` (WebP slices and `index.json`, made by `dokument/verktyg/make_guide_bilder.py` from the phone PDF); the reader loads only the slices near the screen.
- SIE: `SieExport.vouchers` builds the verifications (series, number, date, text, rows); `SieExport.build` writes the file from them and `SiePreviewPage` shows them, so the preview is always what the file holds.

## 3. Data design

### 3.1 Entity relationships

```mermaid
erDiagram
  document_scans ||--o{ invoices : "scan_id"
  document_scans ||--o{ daily_sales : "scan_id"
  document_scans ||--o{ payslips : "scan_id"
  document_scans ||--o{ online_sales : "scan_id"
  invoices ||--o{ invoice_vat : "invoice_id (cascade)"
  daily_sales ||--o{ daily_sales_items : "daily_sales_id (cascade)"
  categories ||--o{ daily_sales_items : "category_id"
  categories ||--o{ category_aliases : ""
```

Other tables: `vat_rates`, `audit_log`, `z_ignored_labels`, `supplier_payment_kinds`, `supplier_hints`. Sixteen tables in total. Foreign keys are enforced (`PRAGMA foreign_keys = ON`).

### 3.2 Data rules

- **Money** is integer öre (`Money`); formatting and parsing of Swedish amounts live in `money.dart`.
- **Moms** rates are basis points; `VatRuleSet` versions the rules by date (6 % food from 2026-04-01; 12 % restaurant service). A category's rate is chosen by the user, never derived from its name.
- **Totals are never stored.** Reports derive every total from records, so they cannot drift.
- **Counting date:** `Invoice.bookingDate` is the due date when present, else the invoice date. Reports, lists, filters and SIE use it. Payslips count on the payout date.
- **Settings** are key/value pairs (`SettingsKeys`): theme, rounding, company form, fiscal start month, reminder settings, tax estimate, tour flag and others.
- **Audit log** records create, update, delete, paid and unpaid events with a time stamp.

### 3.3 Migrations

`Database.open` runs `onUpgrade` step by step (`oldVersion < 2` … `< 9`), each step idempotent (`CREATE TABLE IF NOT EXISTS`, `ALTER`). A customer can jump from any old version to the newest. A test that opens an old-version file and upgrades it is listed as gap G-3 in the test report.

## 4. Key flows

### 4.1 Scan to saved record

```mermaid
sequenceDiagram
  actor U as User
  participant Cam as Camera/Import
  participant Img as Preprocess
  participant OCR as ML Kit OCR
  participant Cls as Classifier
  participant Par as Parser
  participant Val as Validation
  participant Rev as Review page
  participant Rep as Repository
  U->>Cam: photograph or import
  Cam->>Img: image(s), corners adjusted
  Img->>OCR: cleaned image
  OCR->>Cls: text blocks and boxes
  Cls->>Par: document type
  Par->>Val: draft with confidence per field
  Val->>Rev: draft + checks
  opt checks fail and user allows
    Rev->>Rev: optional online reading (Gemini), same validation
  end
  U->>Rev: edit and tap "Godkänn och spara"
  Rev->>Rep: save (duplicate check first)
  Rep-->>Rev: id, audit entry, learn labels
```

Nothing is written before the user's tap. The duplicate check runs before saving and lets the user choose.

For every document type the parsed draft is given a doubt count (`doubtsOf` for Z-reports, `invoiceDoubts`, `onlineDoubts`, `payslipDoubts` in `reading_doubts.dart`). If there are any and the photo is tilted or the print is small (median line height under 26 px), the scan flow reads the photo again, turned by the tilt ML Kit measured (both directions) and/or enlarged two times, and keeps the reading with fewer doubts (`_readAgain` in `scan_flow.dart`). A second reading that ML Kit is clearly less sure of (`TextMerge.notLessSure`, mean line confidence more than 0.03 lower) is never kept: a garbled reading can have fewer doubts only because it has fewer rows. Turning uses cubic interpolation, since nearest-pixel turning made jagged letters. The camera takes photos at the phone's highest resolution. Footer text (web addresses, page numbers) is cut out of rows before parsing, and look-alike characters in short names are folded when comparing with the owner's categories.

### 4.2 Reports and SIE

`ReportGenerator` (monthly, yearly) and `ResultReport.build` take lists of sales, invoices (including payslip pseudo-expenses through `invoicesForReports`) and online sales, and return derived figures. `SieExport` builds verifikationer from the same lists. "Avrunda utgifter" is applied only in `invoicesForReports`, never when saving. The estimated tax comes from `TaxEstimate` and is a display value only.

### 4.3 Lock and unlock

`PinLock` stores a salted PIN hash and a biometric flag in secure storage, counts failed tries with growing waits, and allows a 2-minute grace after leaving the app. `PinScreen` covers the app while locked; the fingerprint prompt opens first when enabled, and the PIN stays available.

### 4.4 Backup

`AutoBackup` is scheduled 20 s after a data change; it writes an encrypted `.bkp` (key derived from the user's password) into the chosen SAF folder, at most one per day, keeping the last three. A manual "send copy" uses the share menu. Restore reads the file, asks for the password and shows what it contains before replacing data.

### 4.4b Payment method

`Invoice.payMethod` (`PayMethod`: bank, cash, owner) is stored in `invoices.pay_method` (database version 10, default `bank`). `SieExport.vouchers(form: ...)` credits `PayMethod.account(form)` for a receipt paid on the day and for the later payment of an invoice; the company form decides 2018 or 2893 for private payments. `BalanceSheet.build` adds account 2000–2299 credits as Egna insättningar to equity. `PaymentDetector` returns a suggested method and the reason; `PayMethodChoice` shows it yellow until the owner chooses. `BankMatcher.match(paidByBank:)` marks a match unsure when it also fits a receipt already paid by bank or card, and returns `explained` payments for the "Redan bokförda kortköp" group.
### 4.4c Z-report payments

`ZCash.read` (in `z_report_parser.dart`) finds card (with Swish) and cash by their labels, starting at the "Betalmetoder" section when there is one, and skips till rows (växelkassa, given växel, insättning, uttag). Card and cash are marked sure when they add up to the day's sales; when only one is found the other is the day's sales minus it, medium (yellow). The figures are kept in `daily_sales` (`card_ore`, `cash_ore`, null when the report does not say) and shown in the Z-report's review page. The till figures were dropped on purpose: registers differ and the reports do not need them. `SieExport.vouchers` debits Företagskonto 1930 for the card share and Kassa 1910 for the rest of the day; `cashReportTable` makes the Kassarapport.

### 4.4d Amounts read above their names, and joined photos

On some photos (an A4 print-out photographed in parts, a curved page) the amount column sits higher than the names, so OCR gives each amount on the row above its name ("5 105,00 kr" / "Kort"). The sum check cannot tell this from the normal pairing: both use every amount. So `ZReportParser._bestReading` adds a reading with `amountFirst: true` right after the plain one: an amount-only row joins the name-only row below it (never a heading or a total). The reading with the fewest doubts (names without amounts, amounts without names) wins, and it comes before the geometric row shifts, so it wins a tie. A reading other than the plain one adds the note "Beloppen stod inte på samma rad som namnen". Card and cash come from the first reading where both were read and add up to the day's sales.

When the sales section starts with an amount line and then a name (`_amountsComeFirst`), the amount-first reading is tried before the plain one, and it is shown even when nothing adds up, so only misread rows are wrong instead of every row. Only that layout gets this rule. An amount line may end with one or two stray letters (`_amountOnly`), and `_bareAmount` reads "151800" beside a name as 1 518,00.

On receipts and invoices, `InvoiceParser._columnTable` reads a table whose headings and amounts are on two rows (11 headings, 11 amounts on a wholesaler's kontantnota): the amount under Summa is a total candidate with score 95, and the Moms columns replace the VAT read elsewhere.

`TextMerge.merge` joins the text of several photos. When no exact repeat is found at the join, rows are matched loosely and in order (similar text, or the same non-zero amount) between the last 120 rows so far and the first 120 of the next photo. With at least three matches that start near the top of the new photo, reach near the end of the old one and do not start at the old text's top (a repeated letterhead), the text is cut in the middle of the overlap, where both photos read best. Without a sales section the reader stops at Grand total, Bokföringsunderlag or Momsgrupp and skips account rows and negative amounts. A badly read "Försäljning per varugrupp" heading is found by comparing letters only (it must be nearer than "per momsgrupp"), and "Försäljningskvitton" counts as the day's sales after the labelled totals.

### 4.4e Redovisarpaket status, message and the moms file

`PackageData.status` is `ready` when nothing included is yellow, `accepted` when every included yellow item is confirmed by the owner, `open` otherwise and `empty` when the period has no verifications. `issuesItem` builds the paper "Att känna till" from the issue list at the time of use, so its status column ("Öppen" or "Godkänd av ägaren") follows the confirmation; `packageContents` adds it whenever there are issues. The Kassarapport is a normal item built by `cashReportTable` and is empty ("Tom") when no Z-report of the period has cash or card figures.

The message to the accountant is `packageMailBody` (greeting, period, open points, sign-off). The page fills the field with it while the owner has not typed; the first edit marks it as the owner's and saves it in the settings table under `package_message_<period tag>`; "Skriv om automatiskt" clears that and refills the field. The text sent is the field, or the automatic text when the field is empty; the README carries it under "Meddelande från ägaren" with the status line.

`VatReturn` (export/moms_xml.dart) takes the ledger of the period (3001-3003 sales, 2611/2621/2631 output VAT, 2641 input VAT, 3004 and 3000 other sales), rounds every figure to whole kronor (half away from zero) and adds the owner's own figures per ruta. Ruta 49 is worked out from the rounded boxes. The XML follows Skatteverket's page "Lämna momsdeklaration via fil i e-tjänsten": `<?xml version="1.0" encoding="ISO-8859-1"?>`, `<eSKDUpload Version="6.0">`, `OrgNr` as xxxxxx-xxxx, `Moms`, `Period` YYYYMM (the last month of a quarter or year), boxes in the form's order, zero boxes left out except `MomsBetala`, no spaces or tabs inside lines. No DTD or XSD is published on the pages read, so the file is not validated locally; Skatteverket checks it at upload. The owner's own figures are stored per period under `vat_manual_<period tag>` as JSON (ruta to kronor).

### 4.5 Activation order, trial and key app

```mermaid
sequenceDiagram
  participant Q as Quee (customer)
  participant F as Firestore (EU, free plan)
  participant N as Quee Nycklar (owner)
  Q->>F: anonymous sign-in, create requests/{id} (name, org, pair hash, status ny)
  Q->>F: create trials/{pair hash} (server time); one trial per pair
  Note over Q: trial = server time + 7 days, stored locally
  N->>F: owner sign-in, list requests
  N->>F: status betald (owner marks payment by hand)
  N->>N: unlock the secret key with the key password, sign BOK1 code
  N->>F: status skickad + code
  Q->>F: get requests/{id}
  Q->>Q: activateLicense(code): name and org are copied to Företag and locked
```

Both apps use the Firestore REST interface with a plain HTTP client (no Firebase SDK). The rules (`firebase/firestore.rules`, kept outside the repositories) allow a customer to create one request and one trial and to read only its own request, and allow the owner (one fixed user id, password sign-in) to list, change and delete requests. `LicenseChecker` accepts a code only if the Ed25519 signature matches the public key in the app; `Repository.licenseState` returns the code state, else the trial, and `mismatch` when the company in Företag differs from the code or trial. The key app unlocks the secret key (PBKDF2-SHA256 600 000 rounds, AES-256-GCM) off the UI thread through a top-level function, because a closure made inside a screen carries the screen's objects and Dart refuses to send them to an isolate.

### 4.4f Cash and card, bank matching, split payment

`CashSummary.of(sales, invoices)` adds Z-report cash and card/Swish (only reports that carry the figures) and what the paid invoices were paid with, per part. "Bank / kort" cannot be split into card and bank: the app has one choice for both. The figures are net, not a balance.

`ZBankMatcher.matchZ` walks the deposits (positive rows) oldest first. A deposit pays the oldest open run of card-takings days (one to seven days, starting at one of the three oldest open days) when it is not above the run's card total and at most 6 % below it. Open days that no deposit paid are grouped into runs; days younger than five days are "väntar". Invoices and receipts paid from the bank or by card use the existing `BankMatcher`, where only the bank part has to equal the payment (`Invoice.bankPart`). `BankMatchFlags` (settings key `bank_match`) keep yes or no per Z-report day and per invoice id; nothing else from the bank file is stored. The hero count reads "x av y" or "–" when no file was read for those days. `checkBankRows` in `bank_match_page.dart` runs both checks on every bank file, wherever it is read, so Försäljning and Utgifter show the same file's answers; invoices marked paid from the bank file count as found.

A split payment is stored in the invoices column `pay_split` (database version 12) as JSON `[["cash",ore],["bank",ore]]`; `payMethod` holds the method of the biggest part. `Invoice.parts` is the split, or the whole amount with `payMethod`. The editor always makes the last part the rest, and `_build` recomputes it from the current total, so the parts add up even if the total is changed afterwards. The SIE file credits one account per part, both for a receipt and for a later payment of an invoice.

The Z-report reminder (`Reminders.zTimes`) is a pure function of the date, the scanned days and the closed days. It is rebuilt with the payment reminders on every data change, so a scanned Z-report cancels its reminder.

## 5. Visual and interaction design

- Brand colours: green (seed) and pumpkin orange; expenses and "Kontrollera" use orange; credit notes and good changes use green; overdue uses red; unpaid uses brown.
- `AppTheme` exposes colours as static getters that read `AppTheme.dark`, set once per frame from the resolved brightness. Therefore they cannot be used in `const` expressions. A global `_ThemeRefresh` marks all elements dirty when the brightness changes so nothing stays in the old theme.
- Report tab colours: Månad `seed` green, År `sales` slate blue, Jämför `compare` violet, Bokslut pumpkin (Resultat) and `balance` graphite (Balans), Redovisning `accounting` petrol. Online sales use the sales blue badge with a teal chip and amount (`onlineAmount`, `onlineChip`).
- Entry fields are filled with the surface colour and a clear outline; the label is always shown and the hint is visible when empty.
- Cards that sit in a row use `IntrinsicHeight` so they have equal height.
- The nav pill is white (light) or near black (dark) with a lamp and light cone on the chosen tab; Skanna is green when idle.

## 6. Security and privacy design

| Topic | Design |
|---|---|
| Data location | Local SQLite and image files in app storage. No server, no account. |
| Network | None unless the user turns on online reading (Gemini) or shares a backup. |
| Secrets | PIN data, backup password and API key in secure storage (Android Keystore). |
| App lock | PIN 4–6 digits with escalating waits; optional fingerprint. |
| Backup | Encrypted with a key derived from the user's password. A forgotten password means the backup cannot be opened; the UI warns about this. |
| Activation | Ed25519 signature check offline; the app holds only the public key; ended codes can be listed in the app. An order sends only company name, organisation number and a hash of the pair; orders are deleted after 30 days. |
| Key app | Secret key locked with the owner's password (never stored); app lock 4-digit PIN and fingerprint; owner login token in secure storage. |
| Online reading | Off by default, own API key, explicit confirmation each time, shows what is sent and to whom. |
| Learning | Stores only printed labels per supplier, never values; viewable and removable. |

## 7. Build and quality gates

GitHub Actions workflow `Bygg Android-APK`: create platform folders, patch Android settings (biometric activity, permissions, signing), install SQLite for tests, `flutter pub get`, analysis (warnings fail), tests (failures fail), build debug and release APK, verify the signing certificate, upload the artifact `bokforing-apk`. The release APK is renamed `Quee.apk` and published to the download repository.

## 8. Design decisions

| ID | Decision | Reason | Consequence |
|---|---|---|---|
| D-1 | Local-first, no server | Privacy, no running cost, works offline | No sync between devices; backup is the safety net. |
| D-2 | Rule-based reader first, optional AI second | Predictable, free, offline; AI only suggests | Odd layouts need the AI step or manual fixes. |
| D-3 | Nothing saved before confirmation | Accuracy and trust beat speed | One extra tap per document. |
| D-4 | Money as integer öre | No rounding drift | Conversions only at display and parse. |
| D-5 | Totals derived, never stored | Cannot disagree with the data | Reports recompute each time. |
| D-6 | Single writer (`Repository`) | One place for audit log and duplicate rules | All screens go through it. |
| D-7 | Expense date is the due date (receipt: its date) | Owner's instruction; matches when money leaves | Invoice date is stored but not used for counting. |
| D-8 | Estimated tax: 20,6 % for AB; own percentage or yearly amount for enskild firma | Tax depends on the owner's situation | Shown as an estimate only. |
| D-9 | Learn labels, not values | Values change every month | Learning helps only odd layouts. |
| D-10 | Fixed signing key in CI | Updates install over old versions | The key secret must never be lost or replaced. |
| D-11 | One orange warning level | Two levels confused users | Less nuance in the UI. |
| D-12 | Company-only functions parked | No company exists yet | See `FUTURE_FUNCTIONS.md`. |
| D-13 | Activation order through Firestore over REST, polling, no Cloud Functions | Free plan, no extra Android libraries, nothing to maintain | The customer's app asks when opened; the owner's list refreshes every 20 s while open (a 15-minute background check is not built). |
| D-14 | One trial per pair of company name and organisation number, hashed | Reports need the correct name and number, so a made-up pair makes the app useless | A real company can order once; no device or name-only checks. |
| D-15 | Report tabs: Bokslut with two parts instead of a sixth tab | Six tabs do not fit one readable row | Balans is one tap deeper. |
| D-16 | The payment method is the owner's choice, only suggested from the paper | A card can be the company's or private; only the owner knows | An extra tap on card receipts; unconfirmed choices stay yellow. |
| D-17 | The moms file is only for the owner to upload; the app never sends it. The owner's own figures are marked and confirmed, not checked | The owner signs and answers for the return at Skatteverket; the app cannot know EU trade or import | An extra confirm tap; typed figures are not in the SIE file. |

## 9. Known design limitations

- Moms and result are calculated from registered documents only; missing documents mean wrong totals (the app shows "Fyll i" notices for incomplete ones).
- Tax figures are rough: no depreciation, interest or personal income are considered.
- Text readers need a reasonable photo; handwritten or heavily skewed documents may need manual entry.
- The text scale and screen-reader support have not been audited (see review record F-07, F-08).
