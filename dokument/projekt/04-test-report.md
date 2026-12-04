# 04 – Test report

Release under test: `v2026.11.13i` (commit `8204b71`, 2026-11-13). Addendum 2026-11-17: see the end of §1.

## 1. Summary

| Item | Result |
|---|---|
| CI run for `8204b71` | Passed: analysis, tests, debug and release APK, signing check |
| Automated test files | 37 on CI at `8204b71`; 2 more written since (`app_update_test`, `reading_doubts_test`) plus new cases in `z_layout_test`, **not yet run on CI** |
| Automated test cases | About 319 (counted from `test(` and `testWidgets(` calls; parametrised cases are counted once) |
| Test code size | About 4 700 lines (library code about 21 000 lines) |
| Code coverage | **Not measured** |
| Manual checklist (03 §6) | **Not executed as a formal run for this release.** Individual features were seen on the owner's phone during development (screenshots), see §4. |
| Update test (03 §7) | **Not executed as a formal run** for this release. Earlier releases were installed over each other by the owner without reported data loss. |

**Addendum 2026-11-17 (release `v2026.11.17e`, key app build 6).** `flutter analyze` is clean and 422 tests pass in Quee (CI green); the key app has 13 tests (codes, lock, cloud) and passes. New automated tests: `z_cash_test` (reading card and cash, the calculated one, SIE split, Kassarapport, saving), `pay_method_test` (accounts, booking, balance with private payments, reading a paper, bank matching, saving), `activation_order_test` (company pair, check digit, trial, mismatch, order and collect against a fake server), `week_cards_test`, `guide_assets_test`, and in the key app `lock_test`, `cloud_test` and a regression test for the isolate error. Checked by hand on the owner's phones: the order flow end to end (order, paid, code, automatic activation), the lock and the key app. **Not yet checked on a phone:** the new report tabs, Bokslut with Balans, Redovisning, the week cards in Utgifter and the online chip; the notification at 09:00; the guide reader on an old phone.

**Addendum 2026-11-18.** `flutter analyze` is clean and 420 tests pass locally (9 new in `z_layout_before_test`: amounts above their names, mixed rows, a garbled thermal report, no-section guards, joining photos, a repeated letterhead, Kontant terms). **Not yet checked on a phone:** the three Z-report and Kontant checks added to 03 on this date.

**Judgement.** The money, parsing, report and data rules are well covered by automated tests. Screens and device behaviour are covered by hand only. The release is suitable for the owner's own use; before wider customer rollout, close gaps G-1, G-3 and G-6 and run the manual checklist.

## 2. Environment

- CI: GitHub Actions on Linux with SQLite installed for database tests; Flutter stable; Java for Gradle. There is no Flutter installation on the development machine, so tests cannot be run locally.
- Manual: the owner's Android phone, light and dark theme.

## 3. Automated tests by area

| Area | Test files (cases) | What they check |
|---|---|---|
| Money, moms, dates | `money_vat_test` (13) | Swedish parse/format, integer öre, moms from a gross amount, rounding, rate rules |
| Reading invoices and receipts | `parsers_test` (23), `phone_papers_test` (14), `phone_papers2_test` (8), `phone_papers3_test` (13), `phone_papers4_test` (24), `phone_papers5_test` (22), `phone_papers6_test` (9), `willys_test` (2) | Document type, total candidates, moms per rate, dates, due date, supplier, own-company handling, cash/change/card, regression for each real layout seen |
| Reading Z-reports | `z_layout_test` (3), `z_fields_test` (6) | Layout and category/label rules |
| Payslips | `payslip_test` (13), `payslip_records_test` (12) | Reading, records, expenses, SIE, backup, rounding |
| Online sales | `online_vat_test` (7) | Partner statements, self-invoice moms, fee invoice |
| Validation and reports | `validation_reports_test` (12), `report_fixes_test` (17), `month_export_test` (5), `comparison_test` (6), `report_charts_test` (1), `result_charts_test` (3), `result_sie_test` (2), `export_test` (2), `tax_estimate_test` (4) | Net + moms checks, report totals, every-day export, year comparison, charts, SIE, estimated tax |
| Data and repository | `repository_test` (5), `hints_duplicates_test` (5), `search_incomplete_test` (10), `payments_test` (7), `storage_test` (5), `avrundning_test` (5) | Save and load, duplicates, learned labels, search and incomplete invoices, paid/unpaid and reminder times, storage, rounding setting |
| Bank file | `bank_import_test` (12) | CSV layouts and amount matching |
| Security | `pin_lock_test` (8), `biometric_lock_test` (6), `license_test` (10) | PIN waits and grace, biometric flow with a fake, signed activation codes |
| Other | `own_company_test` (10), `imaging_merge_test` (5), `ai_result_test` (5), `overview_dark_test` (5) | Own names, image merge, AI result parsing, overview in dark mode |

## 4. Manual observations so far

Seen on the owner's phone during development (screenshots on file with the owner). These are observations, not a formal run:

- Lönebesked review in dark and light mode; date fields, unreadable warning fields and look of entry fields were found and fixed (F-01, F-02, F-03).
- Översikt after the card changes; unequal card heights found and fixed (F-04).
- Fingerprint unlock confirmed working by the owner.
- **In-app update (2026-11-14):** from a build without the fix to release `v2026.11.14` (build 29910225) with "Hämta och installera"; the owner reported that everything worked and the data was intact. This is a first real update test of the update path, not the full checklist.
- Floating navigation bar and spotlight confirmed by the owner after several iterations.

Not yet seen on a phone: the first-run tour, thousands separators in fields, the latest tax estimate cards, "Importera fil" after the error handling change.

## 5. Defects found in this period

| ID | Defect | Found by | Status |
|---|---|---|---|
| F-01 | Warning and "Osäker" fields unreadable in dark mode | Owner screenshots | Fixed in 5b4ad2a |
| F-02 | Dates cut off in half-width fields | Owner screenshots | Fixed (stacked fields) |
| F-03 | Text fields looked inactive (no fill) | Owner screenshots | Fixed in 3e28517 |
| F-04 | Cards in a row had unequal height | Owner screenshot | Fixed in 6ea5585 |
| F-05 | Scan button hidden under the floating bar | Owner | Fixed in 2d293f2 |
| F-06 | "Importera fil" raised an error once | Owner | Error handling added; root cause **not found** (message not captured) |

The full list of findings, including those not yet fixed, is in 05.

## 6. Gaps in testing

| ID | Gap | Impact | Plan |
|---|---|---|---|
| G-1 | No test for `Invoice.bookingDate` (due date counts, else invoice date) or for lists and reports using it | The core dating rule could regress unnoticed | Add unit tests for the rule and one report test |
| G-2 | Code coverage is not measured | Unknown blind spots | Add `flutter test --coverage` in CI and publish the number |
| G-3 | No test that opens an old-version database and upgrades it to version 9 | Customers who skip versions could lose data | Add an upgrade test per schema step with sample old files |
| G-4 | Only a handful of widget tests; review pages, Översikt cards and settings are untested | UI regressions are found by hand | Add widget tests for review pages and cards |
| G-5 | No device test for camera, crop, share-in, notifications, backup folder | Platform integration failures show only on the phone | Keep the manual checklist; consider an integration test run on an emulator in CI |
| G-6 | No second device, no older Android version, no tablet | Layout and permission differences unknown | Test on at least one more phone before wider rollout |
| G-7 | No accessibility test (TalkBack, large fonts, contrast) | See F-07, F-08 | Add to the checklist and run once |
| G-8 | Performance is not measured (OCR time, large databases) | Slowdowns found late | Measure scan time and open time with 12 months of data |

## 7. Conclusion and sign-off

The automated suite is a strong base for the numbers and reading rules. Release to customers should wait for the manual checklist run, G-1, G-3 and the accessibility findings F-07 and F-08.

| Role | Name | Date | Decision |
|---|---|---|---|
| Product owner | | | |

**Addendum 2026-11-20.** `flutter analyze` is clean and 441 tests pass locally (new: `moms_xml_test` for the XML, the own figures and ruta 49; `package_accept_test` for status, "Att känna till", the mail text and the README; `bank_layouts_test` for SEB, Handelsbanken and Nordea column names with invented rows). **Not yet checked on a phone:** the status line, the message field, the moms file screen and its upload at Skatteverket, and the three bank layouts on real files.

**Addendum 2026-11-21.** `flutter analyze` is clean and 462 tests pass locally (new: `cash_summary_test`, `bank_match_test`, `split_payment_test`, `z_reminder_test`, and more layouts in `bank_layouts_test`). **Not yet checked on a phone:** every new screen (tabs, Jämför år, hero rows, bank matching, split payment, Kontroll, Moms), the notification test and the Z-report reminder, the database upgrade from version 11 on the owner's own data, and the bank layouts on real files.

**Addendum 2026-11-26.** `flutter analyze` is clean and 467 tests pass locally (new: `two_rates_receipt_test`; `activation_order_test` now sets the clock). **Not yet checked on a phone:** scanning the same receipt again.

**Addendum 2026-11-27.** `flutter analyze` is clean and 471 tests pass locally (new: `z_avrakning_test`, from a thermal report as the phone read it). **Not yet checked on a phone:** scanning the same Z-report again.

**Addendum 2026-11-27 (2).** `flutter analyze` is clean and 478 tests pass locally (new: `z_learning_test`). **Not yet checked on a phone:** how much the second reading of each photo gains and how long it takes, and the Z-number suggestion after one correction.

**Addendum 2026-11-28.** `flutter analyze` is clean and 483 tests pass locally (new: `z_gap_photos_test`, from a second scan whose two photos did not overlap). **Not yet checked on a phone.**

**Addendum 2026-11-28 (2).** `flutter analyze` is clean and 486 tests pass locally (new: `paper_tail_test`). **Not yet checked on a phone:** the faded guide on the live camera.

**Addendum 2026-11-28 (3).** `flutter analyze` is clean and 489 tests pass locally (new: `pdf_mark_test`). The footers were checked in PDFs rendered on the PC. **Not yet checked:** a printed page.

**Addendum 2026-11-29.** `flutter analyze` is clean and 499 tests pass locally (with `kontroll_colours_test`) (new: `second_reading_gate_test`, `z_a4_printout_test`, `summa_header_table_test`; the last two built from the owner's screenshots, names changed). A second reading is no longer kept when ML Kit is clearly less sure of it, and turned photos are smoothed. **Not yet checked on a phone:** the same thermal Z-report again; a bank file read on one page showing on the other; Kontroll as the first report tab; the camera at its highest resolution (preview smoothness, scan time).

**Addendum 2026-11-30.** `flutter analyze` is clean and 516 tests pass locally (new: `landscape_turn_test`, `z_account_list_test` with three readings of one thermal Z-report, `receipt_payment_words_test`, `invoice_small_fixes_test`, and a phone-layout case in `summa_header_table_test`; all built from the owner's screenshots with names changed). **Not yet checked on a phone:** the same Z-report and receipts again, and how much faster a scan in parts is.

**Addendum 2026-11-30 (2).** `flutter analyze` is clean and 520 tests pass locally (new: `import_rules_test`; a statement case in `invoice_small_fixes_test`). Refactoring steps 1.1 to 1.3 of the architecture review were made one at a time with the full suite run after each. **Not yet checked on a phone.**

**Addendum 2026-11-30 (3).** Refactoring 2.1, 3.1, 3.2 and 3.4 (Repository, the two parsers and models.dart split into part files): `flutter analyze` is clean and all 520 tests pass after each step; the moved text was compared with the old files. No behaviour was changed. **Not yet checked on a phone.**

**Addendum 2026-11-30 (4).** `flutter analyze` is clean and 525 tests pass locally (new: `z_learning_names_test`, with the learned/own split and the one-time clean-up). **Not yet checked on a phone.**

**Addendum 2026-11-30 (5).** `flutter analyze` is clean and 535 tests pass locally (new: `curved_page_test`, `z_lost_dots_test`, `scan_debug_file_test`, `pdf_on_white_test`). Pairing names and amounts in order down the page was built and measured on a curved-page test: it got exactly as many rows right as the existing rules at every drift, so it was removed. **Not yet checked on a phone.**

**Addendum 2026-12-02.** `flutter analyze` is clean and all 541 tests pass locally (new: `z_shifted_accounts_test`, built from a reading with the shop details removed; `invoice_payment_terms_test`; `z_name_menu_test`, which runs the Z review page for a scan and for a saved report at phone width). **Not yet checked on a phone.**

**Addendum 2026-12-03.** `flutter analyze` is clean and all 556 tests pass locally (new: `z_weak_print_test`, with made-up figures). Four badly printed reports from the till were read again outside the repository: amounts, totals, dates, card and cash agree with the paper on all four; three earlier reports gave no worse result. **Not yet checked on a phone** (including the original photos in the troubleshooting file).

**Addendum 2026-12-04.** `flutter analyze` is clean and all 559 tests pass locally (new: `z_two_columns_test` and `z_alias_names_test`, with made-up figures; each fails without its fix). Three new reports from the till were read again outside the repository with the owner's categories and assumed rules: the A4 print now gives total, card, cash and all seven rows right; the report taken in parts gives all rows right; the same report in one photo gives total, card and cash right, with three rows suggested and one left for the owner. Seven earlier reports keep the same total, card and cash, and more rows are counted. **Not yet checked on a phone.**
