# 08 – Architecture review and refactoring plan

Date: 2026-11-30. Scope: `lib/` (128 Dart files, 31 611 lines, 726 internal imports). Nothing in the app was changed for this review.

## 1. Method, and a caution about the graph picture

The graphify picture (`graphify-out/graph.html`) works at symbol level. Its densest "core" is partly an artefact: every Dart wildcard parameter `_` became one shared node, and the ten "most connected" nodes in its report are all named `_`. So this review measures the real structure instead: one node per Dart file, one edge per `import`/`export`. The script is reproducible (networkx: degree, betweenness, PageRank, strongly connected components, Louvain communities, k-core).

Overall shape: density 0.045, largest k-core 9 (29 files). That is a normal layered Flutter app, not a big ball of mud. The real problems are a few god files, four small import cycles and two layer violations.

Layers (folders) and their import counts between each other:

| From → to | Imports |
|---|---|
| ui → domain | 151 |
| ui → app | 48 |
| export → domain | 30 |
| ui → data | 19 |
| data → domain | 16 |
| ui → export | 16 |
| ai → domain | 9 |
| data → app | 4 |
| app → data | 3 |
| domain → export | **1 (violation)** |
| export → ui | **1 (violation)** |

`domain` has no Flutter import and no import of `ui`, `data` or `app`. That is good.

## 2. Metrics

### Top 20 by degree (in + out imports)

| # | File | Degree | In | Out | Lines |
|---|---|---|---|---|---|
| 1 | domain/money.dart | 54 | 54 | 0 | 153 |
| 2 | domain/models.dart | 50 | 47 | 3 | 439 |
| 3 | ui/app_icons.dart | 46 | 46 | 0 | 76 |
| 4 | app/app_controller.dart | 44 | 37 | 7 | 93 |
| 5 | ui/theme.dart | 44 | 44 | 0 | 199 |
| 6 | domain/dates.dart | 43 | 43 | 0 | 67 |
| 7 | ui/widgets/common.dart | 33 | 26 | 7 | 170 |
| 8 | ui/settings/settings_page.dart | 33 | 2 | 31 | 1 080 |
| 9 | ui/review/invoice_review_page.dart | 31 | 7 | 24 | 908 |
| 10 | ui/reports/result_view.dart | 31 | 1 | 30 | 767 |
| 11 | ui/scan/scan_flow.dart | 28 | 7 | 21 | 616 |
| 12 | data/repository.dart | 26 | 14 | 12 | 972 |
| 13 | ui/reports/reports_page.dart | 25 | 1 | 24 | 706 |
| 14 | ui/record_details.dart | 22 | 9 | 13 | 383 |
| 15 | ui/widgets/blur_overlay.dart | 22 | 22 | 0 | 101 |
| 16 | ui/review/z_review_page.dart | 22 | 4 | 18 | 611 |
| 17 | ui/shell.dart | 21 | 1 | 20 | 675 |
| 18 | domain/text_patterns.dart | 20 | 17 | 3 | 241 |
| 19 | ui/dashboard_page.dart | 20 | 2 | 18 | 607 |
| 20 | ui/expenses_page.dart | 20 | 1 | 19 | 420 |

### Top 20 by betweenness (bridges)

| # | File | Betweenness | Lines |
|---|---|---|---|
| 1 | app/app_controller.dart | 0.0314 | 93 |
| 2 | data/repository.dart | 0.0202 | 972 |
| 3 | ui/review/invoice_review_page.dart | 0.0172 | 908 |
| 4 | ui/scan/scan_flow.dart | 0.0160 | 616 |
| 5 | ui/record_details.dart | 0.0139 | 383 |
| 6 | ui/settings/settings_page.dart | 0.0098 | 1 080 |
| 7 | ui/widgets/common.dart | 0.0083 | 170 |
| 8 | ui/dashboard_page.dart | 0.0073 | 607 |
| 9 | ui/shell.dart | 0.0060 | 675 |
| 10 | export/auto_backup.dart | 0.0055 | 184 |
| 11 | domain/models.dart | 0.0054 | 439 |
| 12 | ui/settings/activation_page.dart | 0.0048 | 268 |
| 13 | ui/review/z_review_page.dart | 0.0045 | 611 |
| 14 | ui/review/online_review_page.dart | 0.0044 | 311 |
| 15 | domain/invoice_parser.dart | 0.0042 | 1 849 |
| 16 | ui/reports/moms_file_page.dart | 0.0039 | 357 |
| 17 | ui/reports/result_view.dart | 0.0038 | 767 |
| 18 | ui/history_page.dart | 0.0037 | 29 |
| 19 | ui/unpaid_page.dart | 0.0037 | 173 |
| 20 | ui/reports/reports_page.dart | 0.0035 | 706 |

### Top 20 by PageRank (most depended upon)

| # | File | PageRank | Imported by | Lines |
|---|---|---|---|---|
| 1 | domain/money.dart | 0.1049 | 54 | 153 |
| 2 | domain/dates.dart | 0.0620 | 43 | 67 |
| 3 | domain/models.dart | 0.0459 | 47 | 439 |
| 4 | ui/theme.dart | 0.0339 | 44 | 199 |
| 5 | ui/app_icons.dart | 0.0336 | 46 | 76 |
| 6 | domain/vat.dart | 0.0305 | 14 | 126 |
| 7 | domain/pay_method.dart | 0.0214 | 7 | 70 |
| 8 | data/repository.dart | 0.0211 | 14 | 972 |
| 9 | domain/text_patterns.dart | 0.0207 | 17 | 241 |
| 10 | app/app_controller.dart | 0.0199 | 37 | 93 |
| 11 | app/settings_keys.dart | 0.0149 | 12 | 62 |
| 12 | domain/ocr_models.dart | 0.0141 | 9 | 310 |
| 13 | ui/widgets/blur_overlay.dart | 0.0136 | 22 | 101 |
| 14 | ui/widgets/common.dart | 0.0130 | 26 | 170 |
| 15 | app/biometric.dart | 0.0119 | 2 | 35 |
| 16 | data/database.dart | 0.0103 | 3 | 328 |
| 17 | domain/cost_types.dart | 0.0103 | 10 | 90 |
| 18 | app/pin_lock.dart | 0.0097 | 6 | 183 |
| 19 | domain/report_period.dart | 0.0094 | 10 | 109 |
| 20 | domain/reports.dart | 0.0094 | 8 | 241 |

### Largest files (hotspots by size)

domain/invoice_parser.dart 1 849 · domain/z_report_parser.dart 1 583 · ui/settings/settings_page.dart 1 080 · data/repository.dart 972 · ui/review/invoice_review_page.dart 908 · ui/scan/camera_page.dart 776 · ui/reports/result_view.dart 767 · ui/reports/reports_page.dart 706 · ui/reports/package_page.dart 677 · ui/shell.dart 675.

## 3. Findings

**Stable kernel, not a problem.** `money`, `dates`, `vat`, `theme` and `app_icons` have the highest PageRank but import nothing or almost nothing. Many files depending on small, stable leaf files follows the Stable Dependencies Principle; they need no splitting.

**`models.dart` is the exception.** It is stable too (3 imports), but it holds 12 types from about seven subjects in 438 lines: record metadata (`RecordSource`, `RecordMeta`), the company (`CompanyForm`, `BusinessProfile`), categories (`Category`), Z-report sales (`SalesItem`, `DailySales`), invoices (`InvoiceVatLine`, `Invoice`), payslips (`Payslip`), online sales (`OnlineSale`), and `RegistrationSummary`, a row of the history and "Senaste registreringar" lists. That last one is a read model for screens (used by dashboard, history, scan tab and repository), not a domain entity. It is not urgent: the file is small and the types are plain data. But it should be split by subject before it grows (item 3.4), and `RegistrationSummary` belongs with the query that builds it.

**God modules.**
- `data/repository.dart` (972 lines, about 46 public methods) mixes settings, licence and trial, company profile, own names, learning (aliases, Z label rules, hints), scans, daily sales, invoices, online sales and payslips. It is the second strongest bridge.
- `domain/invoice_parser.dart` (1 849 lines) and `domain/z_report_parser.dart` (1 583 lines) each hold several separate jobs: dates, totals, VAT, supplier and payment for invoices; sections, account list, cash and Z number for Z-reports.
- Big screens: settings_page (1 080), invoice_review_page (908), result_view (767), reports_page (706), shell (675).

**Bridge node with real risk: `app/app_controller.dart`.** It is small (93 lines) but has the highest betweenness, because 35 UI files reach the repository through it (`AppScope.read(context).repo`). It is a service locator. That is acceptable at this size, but every screen depends on it.

**Layer violations (2).**
1. `domain/ledger.dart` imports `export/sie_export.dart`, only for the data class `SieVoucher`. Domain should not depend on export.
2. `export/redovisar_package.dart` imports `ui/widgets/common.dart`, only for `MonthData`, which loads data through the `AppController`. A data-loading class lives in a UI widgets file, and export depends on UI and app.

**Cycles (4 strongly connected groups).**

| Cycle | Files | Cause | Break point |
|---|---|---|---|
| A (8 files) | scan_flow, the four review pages, ai_assist, record_details, unpaid_page | Review pages call `startScan()` from scan_flow ("Skanna igen"); scan_flow opens the review pages. record_details opens the review pages to edit; the review pages call `openRecord()` and use `ValidationList` from record_details. | Pass "scan again" and "open record" into the review pages as callbacks (dependency inversion), and move `ValidationList` to `review_common.dart`. |
| B | models ↔ pay_method | `pay_method` needs only the enum `CompanyForm` from models. | Move `CompanyForm` to its own file; models re-exports it. |
| C | invoice_parser ↔ payment_detector | `payment_detector` needs only `InvoiceParser.isCreditText`. | Move `isCreditText` to a small file both import. |
| D | dashboard_page ↔ history_page | `history_page` needs only `RegistrationTile` from dashboard_page. | Move `RegistrationTile` to `ui/widgets/`. |

Ranked by impact: A (8 files, the scan and review flow, the core feature), then B, C, D (one symbol each).

**Feature-to-feature links in the UI.** review → scan (10 imports) and scan → review (5) are the cycle above. review → settings (4) and reports → settings (4) mean screens reach into settings internals. All other cross links go to `widgets` (the shared design system), which is fine.

**Feature isolation, measured.** For the two real features, the imports going out of each feature's own files:

| Feature | Files | Inside the feature | To the shared kernel | To other features |
|---|---|---|---|---|
| Capture (scan, review, OCR, imaging, AI, the parsers) | 29 | 84 (44 %) | 86 (45 %) | 18 (9 %) |
| Reporting (report screens, export, ledger, reports, periods, balances) | 25 | 64 (36 %) | 78 (44 %) | 32 (18 %) |

The shared kernel here is money, dates, models, vat, text patterns, pay method, theme, icons, common widgets and the app controller. Capture and Reporting import each other directly only twice: the package page and the reports page open a review page to fix a document. Capture's few outside links go to the activation page (5, the review pages check the licence), shared fields and `record_details` (the cycle above). Reporting's go mostly to its own stores (balances, moms figures, bank flags, accounting settings) and to settings pages it opens. Both features can be read and changed mostly on their own; Reporting's links to settings pages are the ones to replace with a small API (item 2.2).

**Communities (Louvain, 5).**

| Community | Size | Internal share | Layers | What it is |
|---|---|---|---|---|
| Shell, settings, app | 36 | 0.40 | ui 18, app 6, domain 6, data 3 | App shell plus settings: a feature plus a layer |
| Scan, review, parsing | 35 | 0.49 | domain 17, ui 14, ai 2, ocr 1, imaging 1 | Capture: a real bounded context |
| Reports, export | 26 | 0.38 | ui 14, export 6, domain 3, data 3 | Reporting: a real bounded context |
| Sales, expenses, repository | 17 | 0.26 | ui 8, domain 6, data 2, notify 1 | Registers, held together by repository and dates: partly accidental |
| Dashboard, models, common | 14 | 0.20 | ui 8, domain 5, export 1 | Overview, held together by models and common: accidental |

The two weakest communities (0.20 and 0.26) are grouped around the shared kernel and the repository, not around a feature.

**Common, shared and utils modules.** `ui/widgets/common.dart` is the only dumping ground: it mixes widgets with `MonthData`, which loads data. `theme`, `app_icons` and `blur_overlay` are clean design-system modules. There is no `utils`, `helpers` or `global` file.

## 4. Refactoring roadmap

Ground rules for every step:
- Behaviour is never changed.
- Every step is a separate commit.
- Before a step: the full test suite passes (516 tests) and `flutter analyze` is clean. After it: the same.
- Moves keep the old import path working by re-export until all callers are moved, so no file breaks half-way.
- The open reading fixes are released first; refactoring does not mix with them.

### Priority 1 – highest coupling and change risk (small, safe moves)

| # | Change | Why it matters | Impact | Effort | Pattern |
|---|---|---|---|---|---|
| 1.1 | Move `MonthData` from `ui/widgets/common.dart` to `app/month_data.dart`; move `loadPackage`/`loadPeriodTable` to an app-level service, keep the package building in export | Removes export → ui and export → app; data loading out of a widgets file | Two layer violations fewer; export becomes pure | S (1–2 h) | Application service, layering |
| 1.2 | Move `SieVoucher` to `domain/voucher.dart`; `sie_export` and `ledger` import it | Removes domain → export | Domain fully independent | S (< 1 h) | Dependency rule (clean layering) |
| 1.3 | Break cycles B, C, D (`CompanyForm`, `isCreditText`, `RegistrationTile` to their own files, old paths re-export) | Cycles make files impossible to change or test alone | 3 cycles gone, no behaviour change | S (1 h) | Extract module |
| 1.4 | Break cycle A: review pages get `onScanAgain` and `onOpenRecord` callbacks from the caller; `ValidationList` to `review_common.dart` | The core scan and review flow is one tangle of 8 files; a change in one forces knowledge of all | Review pages testable alone; scan flow owns navigation | M (half a day) | Dependency inversion, callbacks |

### Priority 2 – architectural improvements

| # | Change | Why it matters | Impact | Effort | Pattern |
|---|---|---|---|---|---|
| 2.1 | Split `Repository` by aggregate: `SettingsStore`, `LicenseStore`, `ProfileStore`, `LearningStore`, `SalesRepository`, `InvoiceRepository`, `PayslipRepository`, all on the same database; keep `Repository` as a thin facade that delegates, so no caller changes at first | 972 lines with 10 responsibilities; second strongest bridge | Smaller files, clearer ownership; callers can move one at a time | M–L (1–2 days) | Repository per aggregate, facade |
| 2.2 | Settings screens stop reaching into each other: reports and review use small functions or a settings API instead of importing settings pages | Feature-to-feature knowledge | Fewer cross-feature imports | S–M | API boundary |
| 2.3 | Give `AppController` narrower access: screens get what they need (the repository, theme, update) through it, but nothing new is added to it | It is the highest bridge; growth there spreads everywhere | Stops the bridge from growing | S (rule, plus review) | Service locator kept small |

### Priority 3 – long-term maintainability

| # | Change | Why it matters | Impact | Effort | Pattern |
|---|---|---|---|---|---|
| 3.1 | Split `invoice_parser.dart` into parts: dates, totals, VAT, supplier, payment (Dart `part` files or small classes), public API unchanged | 1 849 lines; every reading fix touches it | Smaller diffs, easier review | L (2–3 days), low risk thanks to the parser tests | Extract class, strategy |
| 3.2 | Split `z_report_parser.dart` the same way: sections and pairing, account list, cash, Z number and date | 1 583 lines | As 3.1 | L | Extract class |
| 3.3 | Split big screens into widgets per section (settings_page, invoice_review_page, result_view, reports_page, shell) | Screens over 650 lines are hard to change safely | Smaller widgets, fewer rebuilds | M per screen | Composite widgets |
| 3.4 | Split `models.dart` per aggregate (sales, invoice, payslip, profile) with a barrel file that re-exports | 47 importers; one file for all entities | Clear ownership of entities | S–M | Barrel file, bounded context |
| 3.5 | Add an import rule check to CI (domain must not import ui/data/app/export; export must not import ui) | Keeps the layering from slipping back | Violations caught at build time | S | Architecture fitness function |

## 5. Progress (2026-11-30)

| Item | Status |
|---|---|
| 1.1 | Done in part: `YearMonth` and `MonthData` moved to `app/month_data.dart` (re-exported from `ui/widgets/common.dart`); export no longer imports ui. `loadPackage` still lives in export and imports app; moving it is left for later. |
| 1.2 | Done: `SieRow` and `SieVoucher` moved to `domain/voucher.dart` (re-exported from `export/sie_export.dart`); domain no longer imports export. |
| 1.3 | Done: `CompanyForm` in `domain/company_form.dart` (re-exported from models), `isCreditText` and `creditWords` in `domain/credit_text.dart` (InvoiceParser keeps delegating members), `RegistrationTile` in `ui/widgets/registration_tile.dart`. Three cycles gone. |
| 1.4 | Skipped (owner's decision 2026-11-30), and left on purpose before the final release: breaking the scan and review cycle needs a navigation registry set at start-up, and a missed start path would make "Skanna igen" fail. Dart runs the cycle without problems. |
| 3.5 | Done: `test/import_rules_test.dart` fails on any import upwards between layers and on Flutter in domain; checked by adding the old ledger import back, which it caught. |
| 2.1 | Done as one class in parts: `Repository` is now a shared base (`_RepositoryBase`: database, clock, settings, audit log, row helpers) plus one mixin per subject in `lib/data/repository/` (licence, company, categories, labels, scans, sales, payslips, invoices, online sales, overview). Every method is still a member of `Repository`, so no caller changed; `repository.dart` went from 972 to 211 lines. Separate store classes per aggregate would change every caller and are not needed now. |
| 2.2 | Left: the review pages use `requireLicense` and the report screens open the settings pages where the fix is made (balances, company, accounting). That is navigation, not hidden knowledge; cutting it needs a router and adds nothing now. |
| 2.3 | A rule for review: nothing new is added to `AppController`. |
| 3.1 | Done: the private instance methods of `InvoiceParser` moved, per section, into private extensions in `lib/domain/invoice/` (sum check, total, VAT, payment details, supplier). Public members, statics and fields stay in the class; `invoice_parser.dart` went from 1 849 to 858 lines. |
| 3.2 | Done the same way for `ZReportParser` in `lib/domain/z_report/` (account list, readings, rows, matching, account check, Z number); `z_report_parser.dart` went from 1 583 to 650 lines. |
| 3.3 | Skipped (owner's decision 2026-11-30): a big screen is split only when it needs a larger change anyway. |
| 3.4 | Done: `models.dart` is one library in nine part files under `lib/domain/models/` (record meta, company, category, sales, invoice, registration summary, invoice copy, payslip, online sale); every import of `models.dart` works as before. |

How the moves were checked: for every split file the old text was compared with the new files line by line (only the added class-name qualifications differ), `flutter analyze` was clean and the full test suite passed after each step. Private extension methods were first tried in a small Dart program to confirm that the class calls them exactly as before.

Every step: `flutter analyze` clean and all tests passing before and after.

## 6. What not to do

- Do not split `money`, `dates`, `vat`, `theme` or `app_icons`: they are small and stable, and many files depending on them is correct. `models.dart` is split later, by subject, as in 3.4, not now.
- Do not add a dependency-injection framework or a state-management package: the app's size does not need one, and it would touch every screen.
- Do not refactor the parsers before the reading fixes are on the phone and checked: those files change most.
