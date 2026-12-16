# 01 – Requirements and user stories

Baseline: release 2026.11.13 (`v2026.11.13i`), database version 9.

## 1. Purpose and scope

Quee turns paper and PDF bookkeeping documents into checked records, reports, moms figures and a SIE file for the owner's redovisare (accountant). Success means most of the bookkeeping work is already done when it reaches the accountant.

**In scope:** invoices and receipts, daily Z-reports from the cash register, online-sales statements, payslips (lönebesked), monthly/yearly/result/comparison reports, moms estimates, SIE export, bank-file payment matching, payment reminders, backup, lock, user guide.

**Out of scope (see `FUTURE_FUNCTIONS.md`):** filing a moms return, closing a month, payroll (working out wages and tax), balance sheet, anything that needs a company or a server. The app never replaces official bookkeeping or a moms return.

## 2. Users

| User | Description | Needs |
|---|---|---|
| Owner | Small business owner in Sweden, not an accountant. First customer type: restaurant or pub. | Register documents quickly on the phone, see sales, costs and moms, hand clean data to the accountant. |
| Accountant (redovisare) | External, receives reports and a SIE file. Does not use the app. | Complete, correct, importable data. |
| Seller/distributor | Gives customers the APK, a QR card and an activation code. | Simple install, per-customer activation, no store dependency. |

## 3. Constraints

- **C-1** Android now, iPhone later: code stays portable; only Android is built and tested.
- **C-2** No server and no account. All data is stored on the phone.
- **C-3** All user-facing text is Swedish. Money in SEK with Swedish format (`1 250,50 kr`), dates `ÅÅÅÅ-MM-DD`.
- **C-4** Money is stored as integer öre everywhere; floating point is never used for money.
- **C-5** Nothing is saved before the user confirms ("Godkänn och spara").
- **C-6** Distribution outside Google Play: APK behind a QR card, activation checked offline.
- **C-7** VAT is never assigned from a category name; the user picks the rate per category.

## 4. Functional requirements

Priority: **M** must, **S** should, **C** could. "Verified by" names automated test files in `test/`; **Manual** means it is covered by the manual checklist in the test plan (03).

### 4.1 Capture and reading

| ID | Requirement | Pri | Verified by |
|---|---|---|---|
| FR-01 | The user can photograph a document with the camera, with edge detection, tilt hint and a "whole / in parts" mode for long receipts. | M | Manual |
| FR-02 | The user can adjust the four corners of a scanned document; content outside the frame is dropped and the page is straightened. | M | Manual; `imaging_merge_test` (image merge) |
| FR-03 | The user can import a PDF or image file, or share one into the app from another app (for example an e-mail attachment). | M | Manual |
| FR-04 | The app reads text on the device (OCR) and detects the document type: invoice/receipt, Z-report, online sales, payslip. | M | `parsers_test`, `phone_papers*_test`, `payslip_test` |
| FR-05 | For an invoice the app extracts date, supplier, invoice number, total (att betala), moms per rate, due date, OCR reference, bankgiro and plusgiro. The total is never chosen as "the largest number". | M | `parsers_test`, `phone_papers*_test`, `willys_test` |
| FR-06 | For a Z-report the app extracts the business date, sales per category and the total; a name one letter off a category not yet on the report ("Vir" for "Vin") is suggested for confirmation; it does not force the sum to match and shows any difference. | M | `z_layout_test`, `z_fields_test`, `parsers_test` |
| FR-07 | For a payslip the app extracts employee, personnummer, payout date, period, bruttolön, arbetsgivaravgift and preliminär skatt. | M | `payslip_test`, `payslip_records_test` |
| FR-08 | Online-sales statements (for example Foodora) are read; if the paper also carries the partner's fee invoice, the app registers the sale first and then opens the fee invoice as an expense. Moms printed on the paper is used as it is, with its rate, or with the one rate that fits the amount when none is printed; a printed moms that does not fit a rate the owner picks gives a note. Without moms on the paper the owner picks the rate they sell at (0, 6, 12 or 25 %; required for a new payout), remembered per partner and filled in next time, and the moms is taken out of the amount (amount × rate / (100 + rate); the amount is kept as printed). | S | `online_vat_test`, `online_rate_test`, `phone_papers*_test` |
| FR-09 | The user can enter any document type manually without a scan. | M | Manual |
| FR-10 | Optionally, a second reading can be done online (Google Gemini) with the user's own API key. It is off by default, asks every time, and its result passes the same validation. | C | `ai_result_test` |

### 4.2 Check and save

| ID | Requirement | Pri | Verified by |
|---|---|---|---|
| FR-11 | Every extracted value is shown with a confidence marker; values that need a check are flagged (one orange level). | M | Manual |
| FR-12 | The user reviews and edits every field before saving; nothing is saved without confirmation. | M | `repository_test` (save path); Manual |
| FR-13 | Validation checks that net + moms equals the total and that moms per rate matches the total moms; a mismatch is shown, never silently corrected. | M | `validation_reports_test`, `money_vat_test` |
| FR-14 | The app warns about probable duplicates (same OCR number, same supplier and number, same date and amount, same amount within 10 days) and offers "Visa befintlig" or "Registrera ändå". | M | `hints_duplicates_test` |
| FR-15 | An invoice can be marked as a credit note; amounts become negative and reduce costs and input moms. | M | `repository_test`, `validation_reports_test` |
| FR-16 | An invoice can be marked "Ingen moms"; the moms fields become inactive, and a 0 % row is stored. | M | `search_incomplete_test` |
| FR-17 | An invoice with several moms rates shows one row per rate; with one rate no duplicate amount is shown. | M | Manual |
| FR-18 | Each invoice has a cost type (for example Varuinköp, Lokalhyra, El, Säkerhet). The app suggests the type per supplier. | M | `report_fixes_test`, `month_export_test` |
| FR-19 | An expense counts on its due date (förfallodatum); if it has none (receipt) it counts on its own date. | M | `invoice_dates_test` (both dates read apart in five layouts; `Invoice.bookingDate`; Historik and Senaste registreringar use it too). |
| FR-20 | Paid status is suggested (receipt, card payment, stamp BETALD) and confirmed by the user; unpaid invoices appear under "Att betala". | M | `payments_test` |
| FR-21 | A payslip is a record of its own; its cost (bruttolön and arbetsgivaravgift, no moms) appears in expenses, reports and SIE on the payout date. | M | `payslip_records_test` |
| FR-22 | The app learns, from the user's corrections, the printed label that precedes a value for a supplier, and reads that label first next time. It never stores values. | S | `hints_duplicates_test` |
| FR-23 | Records can be edited and deleted (after confirmation); every create, update, delete and payment change is written to an audit log. | M | `repository_test` |
| FR-24 | The user can see the original image and the read text of a saved record. | S | Manual |

### 4.3 Overview, lists and reports

| ID | Requirement | Pri | Verified by |
|---|---|---|---|
| FR-25 | Översikt shows the month's sales and expenses compared with the previous month, a six-month chart, weekday averages, calculated moms, the five latest registrations, a backup card, an "Att betala" card with the next due date, and when the activation ends. | M | `overview_dark_test`, `comparison_test` |
| FR-26 | Försäljning and Utgifter list a month at a time with totals, share bars, search and filters; incomplete invoices are marked "Fyll i". | M | `search_incomplete_test` |
| FR-27 | Månad report: one row per day with sales per category, expenses and moms; empty days are hidden in the app but always present in PDF, Excel and print. | M | `month_export_test`, `export_test` |
| FR-28 | År report: every month with sales, online, expenses, output and input moms, moms difference, and a card with the year's result and moms. | M | `report_charts_test`, `export_test` |
| FR-29 | Resultat report (in Bokslut): income, costs per cost type and result, without moms, for a month, quarter, half-year or financial year, with a waterfall chart and a cost-share view. | M | `result_charts_test`, `result_sie_test` |
| FR-30 | Jämför compares two years month by month with percentage change. | S | `comparison_test` |
| FR-31 | Månad and År show an estimated tax to set aside: 20,6 % for aktiebolag; for enskild firma the owner's own percentage or yearly amount. Labelled as an estimate. | S | `tax_estimate_test` |
| FR-32 | Reports can be exported as PDF, Excel/CSV and printed. | M | `export_test` |
| FR-33 | "Avrunda utgifter" shows costs in whole kronor (half up) in lists and reports without changing saved amounts. | S | `avrundning_test` |
| FR-34 | A SIE file (type 4) for a period can be sent by e-mail or saved; verifikationer for invoices, payments, Z-reports and payslips (series D). | M | `result_sie_test` |
| FR-35 | Moms is shown as "beräknad" and is never presented as a moms return. | M | Manual |
| FR-51 | Rapporter has five tabs in one pill, each filled with the colour of its page's hero when chosen: Månad (green), År (blue), Jämför (violet), Bokslut (pumpkin) and Redovisning (petrol). The widths follow the labels so that all five fit. | M | Manual |
| FR-52 | Bokslut has two parts chosen at the top: Resultat (FR-29) and Balans, a balance sheet draft on the last day of the period (assets, equity and debts, balance check) built from the opening balances and the verifications. Without opening balances it says what is missing and links to them. | M | `balances_test` (figures), Manual (screen) |
| FR-53 | Redovisning gathers what the accountant needs in the order it is used: Redovisarpaket, SIE file and preview, the bookkeeping reports and the balance papers (balansräkning, avskrivningsplan, lånplan), each with PDF, Excel and print; one period is shared with Bokslut. | M | `report_fixes_test`, `package_test`, Manual |
| FR-54 | Försäljning and Utgifter list their rows in one fold-out card per week (this week or the newest open). Online sales keep the Z-report's blue date badge and add an "Online" chip and a teal amount. | S | `week_cards_test` |
| FR-91 | The PDF footer of the monthly, period, year, cash, control and result reports and of "Att känna till" shows the Quee logo and name. Sensitive papers and those that can go to an authority (VAT basis, voucher list, general ledger, trial balance, income statement, balance sheet, depreciation and loan plans) show only the date. A new report has no mark unless it is set. | C | `pdf_mark_test` |
| FR-92 | On a Z-report whose sales section starts with an amount line followed by a name (an A4 print read from a photo), amounts are paired with the name below them; this pairing wins a tie and is used even when the rows do not add up. Other Z-reports keep the name-then-amount pairing. One or two stray letters after an amount ("158,00 KN") still count as an amount line, and a bare number of five to seven digits ending in 00 beside a name is kronor and öre ("151800" = 1 518,00). | S | `z_a4_printout_test` |
| FR-93 | A receipt or invoice table with five or more column headings and one row of exactly as many amounts below (maybe after a row of VAT rates only) is read column by column: the amount under Summa, Att betala or Totalt is the total, and Moms 25/12/6 % columns give the VAT, with the net from a Momspl. belopp or Underlag column just before. With more amounts than headings (headings read into one cell) and the sum heading last, the table is read from the right. With no VAT read, a printed amount that is exactly the VAT of the total at one rate is taken, on a paper that mentions moms. "Mottaget" is not used as the total (cash received can differ from the sum). | S | `summa_header_table_test` |
| FR-96 | When a Z-report's rows do not make up the day, its Bokföringsunderlag rebuilds them: sales accounts 15xxxx paired with moms accounts 17xxxx (by the last two digits, or by name when the digits were misread; letters read for digits are repaired). Each category's amount is net plus moms when they fit a rate, otherwise what the net or the moms gives at the category's rate (then the other rates), or an amount printed on the paper within 1,50 kr of that; one category may take what is left when that is printed or close. The rows are used only when exactly one choice adds up to the total read, or to an amount printed at least twice ("11 524 00" without its comma counts). Card and cash: when they don't make the day, the one that with the total gives an amount printed on the paper is used; with neither read, a Betalmetoder row with a count ("Kurrt (54) 8 348,00") is used when it clearly says Kort or Kontanter and no other row disagrees. A four-digit year after "Z-rapport" is not the Z number, and "Rapporl Z1-209" is read. | M | `z_account_list_test` (three readings of one paper) |
| FR-99 | The review screen saves a troubleshooting file ("Spara felsökningsfil" under Avläst text) through the system save dialog: a zip with the photos, the read text, the rows with positions (one-photo scans) and the build number. The app sends nothing itself; the owner sends the file to the developer. Replaces copying the rows to the clipboard. | M | `scan_debug_file_test` |
| FR-100 | On the Z-report review screen the name of a row read from the report is a menu: the read name (marked "avläst") and the owner's categories. Picking a category name also counts the row as that category. Only the read name is ever learned as a rule; a picked name is not. When a saved report is edited, every row has the same menu and picking a name changes its category. | M | `z_name_menu_test` |
| FR-101 | In the Z-report account list, a sales row whose amount fits no rate against its own moms row, but fits exactly one other moms row that no other sales row fits, takes that moms row's account and name (a row read beside the amount of the row above). A longer category name whose every word is in the read name, whole or by its first three letters, is suggested over a shorter one ("Mat avhaLnL" is Mat avhämtning). | M | `z_shifted_accounts_test` |
| FR-102 | When an invoice prints no due date but prints payment terms ("30 dagar netto", "netto 30 dgr", "Betalningsvillkor 30 dagar", "Betalas inom 10 dagar"), the due date is the invoice date plus those days (1 to 120), at medium confidence with a note. Rows about complaints, reclamation or late interest are never read as terms. A printed due date always wins. | M | `invoice_payment_terms_test` |
| FR-103 | Z-report names that were misread are compared with the owner's categories as a set: each category at most once, and the assignment with the highest total score wins. When the rows make the total, a name is counted if (1) the sums per VAT rate of the assignment are printed in the VAT table, (2) the name equals one category only, once look-alike letters count as one, or (3) the account list proves the row's rate. Otherwise it is suggested, and not at all when two choices are equally good. A rate the account list proves always excludes other rates. | M | `z_weak_print_test`, `z_shifted_accounts_test` |
| FR-104 | A Z-report that starts at 17:00 or later and ends 14 to 30 hours later is suggested on the day it ended, at medium confidence with a note. Other reports keep the day they started. | M | `z_weak_print_test` |
| FR-105 | The day's sales are after returns: card plus cash is used instead of the sales receipts when the difference is printed and the account list makes up exactly that sum, or, without an account list, a printed return row is that difference (the owner then takes it off the right row). An unread total is taken from card plus cash only when the account list makes it up, or when the sum is printed on the report. | M | `z_weak_print_test` |
| FR-106 | "Z -RAPPORT" is recognised as a Z-report. Words found on any paper (weight below 2) never make an invoice certain; the user chooses. | M | `z_weak_print_test` |
| FR-107 | The troubleshooting file also holds the camera's own photos. They are kept only while the scan is reviewed and are deleted when it is saved or cancelled. | S | Code review |
| FR-108 | A Z-report page with two text columns (an A4 print from the till's web page) is read column by column: the right column is placed under the left one before rows are formed. It counts as two columns only when a band in the middle of the page is crossed by at most two lines and both sides hold at least eight lines with words; a thermal slip, with only amounts at the right, is never split. | M | `z_two_columns_test` |
| FR-109 | Misread Z-report names (FR-103) are also compared with the names in the owner's rules (Fält på Z-rapport), each name at most once; a rule name counts as the category it points to. The note names both: "Liknar "Drycka", som räknas som Konfektyr". | M | `z_alias_names_test` |
| FR-110 | In a Z-report, a G, O, U or C between digits of an amount or a time is read as 0, a time without a colon ("22 00") is read, and an amount on a row without VAT ("exkl. moms", "netto") is never taken as the day's total. | M | `z_two_columns_test`, three till reports read outside the repository |
| FR-111 | The Försäljning hero shows the month's days as dots in its top right corner (7 a row): filled orange with a Z-report, a ring for an open day before today without one, a dash for closed days, faint ahead; a tap says how far the month has come in a short note at the top middle. Once per month a dialog says when every open day of the previous month has a Z-report, with that month's sales. The message after saving a Z-report gives the count of open days up to today. The Moms tab shows a "Klar för Skatteverket" meter (period over, Z-report for every open day, reports matching their rows, invoices filled in; payslips do not count) with a hint for each unmet check, the invoices one opening the list. The bills pill reads "Att betala" and a short "Inga räkningar väntar" shows after the last is paid; the Att betala page shows a medal when nothing is owed. Saving or sending the moms file, SIE file or accountant package shows a short dialog with a picture (coins into a box, a sheet into a folder, papers into a parcel), still when the phone reduces motion. In January the overview shows last year in short (best month, strongest weekday, documents, time saved, at least 4 minutes a document, rounded down), until closed, then for a week as a fold-out under Jämför år; Inlärda fält starts with how much the app has learned. All of it lives in `lib/ui/harvest.dart`, used only on lines marked HARVEST, and can be removed without touching anything else. | S | `harvest_test` |
| FR-112 | A Z-report whose sales rows add up but with two or more rows without a name is also read from the Bokföringsunderlag, which is used only when it makes up a total printed on the paper. Account rows whose number lost its first figures (left edge cut off) count by the word after the number (Försäljning or Moms); a moms row whose sales row was lost gives the amount from its rate; a garbled name (or one of its words) goes to the category at that moms, or at the rate its net gives, it is clearly closest to. Account amounts read with an i for a 1 ("-i 107,53") or wide spaces ("-1   506,26") are joined; a sales row whose amount is misread pairs with the one open moms row whose net it prints in kronor ("141 1.00" with moms 35,40 gives 141,60); a row whose net and moms agree never takes what is left of the total. A settlement amount with a figure lost in the thousands ("13 00,00") is not used; card and cash are then read from Betalmetoder rows such as "Kunl anter (8) 1 583,00". | M | `z_cropped_test` |
| FR-114 | Svenska Spel's weekly Redovisning for a gaming machine (cash and card) is stored with the online payouts but never called online sales (own scan question, own row "Svenska Spel" in the month report, PDF and table export; the online total excludes it). OCR misreads (split words, á, O for 0, "4,531,50") are tolerated: date = Skapad, amount = Er andel (sales without moms, account 3004, not in the Z-report), Summa kontanter (cash kept in the till, minus when more was paid out), Att erhålla (plus) or Att inbetala (minus) moved in the bank on Tillhanda, week number. Cash + settlement − Er andel is Svenska Spel's rounding (account 3740); more than 1 kr off gives a note. The cash counts in Kontant in and the settlement in Kort och Swish in (income by card, both under Kassa denna månad); a bank file checked under Försäljning mot bank shows each settlement due in the file as found (same amount to the öre within 3 days of Tillhanda) or not. | S | `svenska_spel_test` |
| FR-118 | Jämför år shows, beside the lines and the table, bars per month (or quarter) with the years side by side, and the newest year minus the one before as green and red bars in thousands. | S | manual |
| FR-129 | A phone that has ordered or been activated writes the company card's address (only filled-in parts) into its own orders for the same org number, at start once a day, after a change and when the card is saved. The Firestore rules let a customer change only street, zip and city on their own order. | S | `activation_order_test` |
| FR-128 | When the first photo is soft (sharpness under 300) the camera takes up to two more at once and keeps the sharpest whole photo, if it is at least 10 % sharper than the first; the rest are deleted. Not with flash on Auto or På. A second, closer reading of small print enlarges the photo by a factor from the measured line height (lines under 26 px, towards about 30 px, between 1.3 and 3 times). Photos and readings are never mixed. | S | `auto_capture_test` |
| FR-127 | The activation order also carries the company's street, post code and city when filled in (optional fields street, zip, city in the request). A server that refuses them gets the order again without them, so the address never stops an order. The keys app shows the address on orders and customers. The Firestore rules allow the three optional fields (firebase/firestore.rules; deployed by the owner before the app version that sends them). | S | `activation_order_test`, keys app `cloud_test` |
| FR-126 | Reminders for the arbetsgivardeklaration and moms that are calculated and not marked as paid: N days before (the bills setting) and on the last day, at 09:00. Last days follow Skatteverket's rules (month and quarter: the 12th of the second month after, the 17th in January and August; year: 12 May for an enskild firma, by the year end for an aktiebolag), moved past a weekend. Moms also shows in Att göra and Kommande betalningar. | S | `tax_dates_test`, `tax_reminders_test` |
| FR-125 | The camera focuses and meters where the owner taps. With "Auto" on (off by default) it takes the photo when the document is steady and its sharpness has settled; it takes one photo per steady view. | S | `auto_capture_test` |
| FR-124 | Översikt shows, under the month card, "Att göra" (overdue bills, bills due in 3 days, an arbetsgivardeklaration overdue or due in 7 days, days without Z-report, incomplete invoices) and "Kommande betalningar" (bills and arbetsgivardeklaration in the next 30 days with the total). Each is hidden when empty. The bills pill stays. | S | manual |
| FR-123 | SKV, part Övrigt: the periodisk sammanställning of a month or calendar quarter (buyers with VAT number, goods, triangular trade, services; SKV574008 text file) and the inkomstdeklaration of the financial year as INFO.SRU and BLANKETTER.SRU: the NE attachment for an enskild firma, INK2, INK2S and INK2R (with the balance sheet only when the opening balances add up) for an aktiebolag. Only the registered company form's section is shown. An aktiebolag can book the estimated tax on the year's result (8910 against 2512) with one confirmed entry; it is kept out of the payment lists. Both were checked in Skatteverket's file-transfer test service. A period ribbon under the tabs is shared by all tabs. | S | `periodic_summary_test`, `sru_ne_test`, `sru_ink2_test`, `dokument/verktyg/skv_testa.py` |
| FR-122 | Rapporter has the tab SKV (after Bokslut) in place of Moms, with three parts: Moms, Arbetsgivare (checks, per-employee sums, monthly AGI file, underlag) and Betalningar (amounts to pay, bankgiro and OCR to copy, paid list, report). The AGI underlag and the payments report are items in the redovisarpaket. The Redovisning SIE card holds only the SIE rows. | S | `tax_payment_test`, `agi_test` |
| FR-121 | AGI and moms can be marked as paid with a date and amounts the owner can type. The payment is booked from the bank (AGI against 2710 and 2731, moms against 2650), so the bank balance, the debts and the SIE file follow it. Removing it asks first. The bank-file import offers payments to Skatteverket that equal the amount owed to the krona. | S | `tax_payment_test` |
| FR-120 | Under Redovisning, for a month: the payslips paid out are added up per person, the arbetsgivaravgift is worked out by age (rates of 2026 and 2027), and the amount to pay, the due date and the AGI XML file (schema 1.1) are made. A fee on the paper that differs is shown. The owner uploads and signs at Skatteverket. Benefits, absence and sick pay are not included. | S | `agi_test`, Skatteverket test service |
| FR-119 | Redovisning: one row per report, a press offers PDF, Excel and Skriv ut. The missing-data count in the hero opens the records to fix. The opening-balances row sits inside the yellow card while balances are missing. | S | manual |
| FR-117 | Settings: one card per group with its entries named under the title; a press unfolds the card in place, one at a time. The company card on top unfolds the company entries. Search (a box over the page, closed with ×) and light/dark (three icons) are two icons in the bar; the search takes the user's own words (every word must match an entry's phrases) and says where each hit is. Groups: Företag (the company card), Försäljning, Utgifter och skanning, Påminnelser, Säkerhet, Data, Hjälp, Appen. | S | `settings_cards_test` |
| FR-116 | A bank file may also be camt.053 (ISO 20022 XML, any version): booked SEK entries only, a batch entry as one row with the amount that moved on the account, text from the bank's note, the other party, the message and the OCR reference. Saldo per row follows from the opening balance; a closing balance that does not follow, other currencies and several accounts in one file are said. Used everywhere the CSV is (FR-113, matching against the bank). Not yet tested on a real bank's file. | S | `camt053_test` |
| FR-115 | Z-report rows on a slightly tilted photo pair each name with its own amount: the page tilt is the median of the line angles ML Kit measured, leaving out the exact 0 it gives for lines it did not measure. A row whose category is sure (from the account list, or proven by moms, name or account list) is shown by the category's name, not by the garbled text read. In the account list an amount whose decimal comma was read as a space at the end of the row ("345 29") counts, a single stray letter after a name ("Tobuk G") is not a word of it, and an amount read in the sales section counts as printed on the paper when one entry takes what is left of the total. | M | `z_tilted_accounts_test` |
| FR-113 | In Ingående balanser a Bank entry can take its amount from the bank's CSV file ("Hämta från bankfil"): the saldo after the last row before the balance date, or, when the file starts later, the saldo before its first row with that day named. A file without a Saldo column says so; the owner checks the figure and saves; the file is not stored. | S | `bank_opening_test` |
| FR-113b | Ingående balanser can be filled from a SIE file: the balance accounts on the balance date, equity and result accounts left out, confirmed before it replaces the rows. | S | `opening_balances_test` |
| FR-113c | Kassa can be counted on a later day; the opening figure is worked back from Z-reports, cash purchases and bank deposits. A Z-report without cash and card figures gives a warning. | S | `opening_balances_test`, Manual |
| FR-113d | An asset can be valued from purchase price and year (20 % off per year, nothing after five), stock from a count list, and a new company can state that it had nothing. | S | `opening_balances_test`, Manual |
| FR-113e | A cash deposit at the bank is typed in by hand: Kassa to Företagskonto, SIE series H, and in the cash figures. | S | `opening_balances_test` |
| FR-113f | The stock count has its own page: saved as it is typed, exported as PDF or Excel, and part of the Redovisarpaket. | S | `opening_balances_test`, Manual |
| FR-113g | Byggnad och mark and Annan fordran are kinds of their own (NE B2/B3 and B8). | S | `opening_balances_test` |
| FR-113h | A paper naming a supplier booked before is not asked about as the owner's sale; a Z-report or pay slip never is. | S | `own_invoice_test` |
| FR-113i | A card company's monthly fee statement is read as a cost without moms: the fees total and the issue date. | S | `invoice_small_fixes_test` |
| FR-113k | On a tablet (shortest side 600 dp or more) the bottom bar is a rail on the left and pages use two columns (Översikt, Utgifter, Skanna) or a centred column; pages opened on top are centred at 840 dp. A phone, also sideways, is unchanged. | S | `tablet_layout_test` |
| FR-113j | Nyheter lists only the latest four releases; older entries are deleted from `lib/domain/release_notes.dart` when a new one is added. | S | `release_notes_test` |
| FR-98 | A Z-report row name read without its dots ("Avhamtning" for "Avhämtning") counts as that category or own rule when only one fits; when two fit, the owner chooses. | M | `z_lost_dots_test` |
| FR-97 | A Z-report row name the owner gives a category is kept as a rule only when it looks like a name (letters only, at most three words, not one letter off a category) and when it comes back on a later report (first sightings are noted, up to 300). A name the phone misread comes out different every time and never becomes a rule. Learned rules are listed under Inlärda fält (Z-rapportens rader), the owner's own under Fält på Z-rapport (a settings list `z_label_learned` tells them apart; the first time, rules saved more than ten minutes after the first one count as learned). Once, at start, learned rules for misread names are removed. | M | `z_learning_names_test` |
| FR-95 | Each row in Kontroll has a colour: green when fine, yellow when a document or file is missing (a Z-report, the bank file, days the bank file does not cover, opening balances), violet for invoices with fields to fill in, red when something is wrong (a Z-report that differs from its rows, balances that don't add up, a card deposit not found, overdue invoices). | S | `kontroll_colours_test` |
| FR-94 | The scan camera uses the phone's highest resolution (`ResolutionPreset.max`); a page keeps up to 4000 px on the long side, a narrow strip up to 4600 px. The flash starts on Auto. Corners the owner places on the photo are the paper: no further crop by brightness, so a part of the paper in shadow is kept. | S | On a phone |

### 4.4 Payments and reminders

| ID | Requirement | Pri | Verified by |
|---|---|---|---|
| FR-36 | A bank CSV file can be matched against unpaid invoices (exact amount); the user confirms every match; the file is not stored. | S | `bank_import_test` |
| FR-37 | Reminders are shown before and on the due date, with a lead time the user sets. | S | `payments_test` (reminder times); notification display is Manual |
| FR-62 | A paid invoice or receipt records how it was paid: Bank / kort (1930), Kontant (1910) or Privat (2018 for enskild firma, 2893 for aktiebolag). It only decides the account in the SIE file and the ledger; moms and the result are unchanged. Records from before the choice read as Bank / kort. | M | `pay_method_test` |
| FR-63 | After a scan the choice is yellow ("Kontrollera") until the owner has tapped one; the paper only suggests (Kontant with change, card slip). Marking an unpaid invoice as paid asks for date and method; paid rows show a grey label with the method. | M | `pay_method_test` (suggestion), Manual (screen) |
| FR-64 | The balance sheet counts the owner's private payments: as Egna insättningar in equity (enskild firma) or as Övriga skulder (aktiebolag), so it still balances. | M | `pay_method_test` |
| FR-65 | The bank file is matched against unpaid invoices only. A match is ticked in advance only when sure; same amounts, or a fit with a receipt already paid by bank or card, leave it unticked with a note. Payments of receipts registered as Bank / kort are listed as already booked, not missing; the method of a bank-marked invoice is set to Bank / kort. | M | `pay_method_test`, `bank_import_test` |
| FR-66 | A Z-report records how much was paid by card (Swish counts with card) and by cash. The reader looks for these figures by their labels (section "Betalmetoder" first; kontant, kontanter, kontant försäljning, kontant netto and others) and ignores the till rows (ingående och utgående växelkassa, given växel, insättning, uttag), because registers differ. When only one is found the other is the day's sales minus it, shown yellow "Kontrollera". The figures are shown inside the Z-report, never as separate lines in the Försäljning list. | M | `z_cash_test` |
| FR-67 | The SIE file books a Z-report day's takings on Kassa 1910 for the cash part and on Företagskonto 1930 for the card share when the split is saved (the verification still balances); without a split everything stays on Kassa. | M | `z_cash_test` |
| FR-68 | Redovisning has a Kassarapport (PDF, Excel, print): per day cash and card, with a total row. | S | `z_cash_test` |
| FR-69 | In Redovisarpaket every yellow row (something to see over or fill in) opens one list of all yellow points; each point opens the document or page where it is fixed. A yellow row is left out of the package until the owner confirms, in a second step, that it may be sent as it is (the owner takes the responsibility). When the points are fixed the rows turn normal again. A Z-report whose rows differ from its total is such a point; the app never corrects it. | M | `package_accept_test` |
| FR-70 | The home page's Försäljning and Utgifter compare this month so far with last month up to the same day of the month (on the 18th: 1st to 18th of last month), not with the whole last month. | S | on a phone |
| FR-71 | The Redovisarpaket holds a Kassarapport (cash and card per day) and, when something is open, a paper "Att känna till" for the accountant that lists every open point and whether the owner confirmed it. | S | `package_accept_test` |
| FR-72 | The Redovisarpaket page shows a status line: ready, ready with points the owner confirmed, or the number of points to look at (a tap opens the list). | S | `package_accept_test` |
| FR-73 | The page has a message to the accountant that is written automatically from the package and can be edited freely; the text is kept per period, goes into the e-mail and the README, and "Skriv om automatiskt" restores the automatic text. | S | `package_accept_test`, on a phone |
| FR-74 | "Momsfil till Skatteverket" (Redovisning) builds the momsdeklaration of a month, quarter or year as the XML file of Skatteverket's file upload (eSKDUpload 6.0): whole kronor, boxes in the form's order, ruta 49 = 10+11+12+30+31+32+60+61+62 minus 48, ISO-8859-1. The owner saves or shares it, uploads it and signs at Skatteverket. The app sends nothing. | S | `moms_xml_test`, on a phone |
| FR-75 | The owner can type the boxes the app cannot know (EU trade, reverse charge, import, withdrawals, extra input VAT) per period; they are marked DINA, are not checked and are not in the SIE file, and the file can be saved only after the owner confirms responsibility for them. | S | `moms_xml_test`, on a phone |
| FR-76 | The bank file import also finds the column names of SEB, Handelsbanken and Nordea exports (layouts from memory, not tried on real files). | C | `bank_layouts_test` |
| FR-77 | Försäljning, Utgifter and Månad show cash and card: a second row in the hero (Kontant, Kort och Swish / Bank / kort, and a bank count), and on Månad a card "Kassa denna månad (netto)" with cash in minus cash out and card in minus bank/card out. The text says netto, not saldo. | S | `cash_summary_test` |
| FR-78 | "Mot bank" on Försäljning and on Utgifter read a bank file the owner picks and match card takings to deposits (several days in one deposit, a fee of up to 6 % below) and bank/card payments to receipts and invoices; only yes or no per Z-report day and invoice is kept. One bank file answers both: read on Försäljning, Utgifter or in "Matcha betalningar från bankfil", it updates both (`checkBankRows`). | S | `bank_match_test`, on a phone |
| FR-79 | A payment can be split into parts (Kontant, Bank / kort, Privat) with an amount each; the last part is the rest. The split is saved, booked per part in the SIE file, counted per part in the cash figures, and only the bank part is looked for in the bank file. | S | `split_payment_test` |
| FR-80 | The report tabs are Kontroll (first, opens by default), Period (Månad | År), Moms, Bokslut and Redovisning. "Jämför år" is a button on the start page and compares two to four years month by month or quarter by quarter. | S | on a phone |
| FR-81 | Bokföringsrapporter holds the Månadsrapport (a month) or Årsrapport / Periodrapport (a year, quarter or half-year) with PDF, Excel and print. | C | on a phone |
| FR-82 | A reminder at 18:00 for an open day with no Z-report: the same evening, the evening after (default) or two evenings after, or off; days that fall on the same evening come in one notification. | C | `z_reminder_test`, on a phone |
| FR-83 | Payment reminders use their own notification channel with high importance and a white status-bar symbol. A temporary test tile was used to check the notifications on the owner's phone (worked 2026-11-22) and has been removed. | C | on a phone |
| FR-84 | Settings → Mer has a Kontakt tile (Quee.apps@gmail.com) and the same line in Om appen. | C | on a phone |
| FR-85 | Z-report payments: "Avräkningskonto Kort / Kontanter" is used first because it counts returns and cash paid out; what it does not say is taken from "Betalmetoder". When the two differ, both are told. Settled card plus settled cash is also the day's sales when the total cannot be read. | M | `z_avrakning_test`, on a phone |
| FR-86 | Z-report rows are checked against the "Bokföringsunderlag": a sales and a moms account whose figures fit a VAT rate prove a row's amount; this names unread rows, and changes one misread digit only when the rows then make up the day's sales. Every row it touches says so. A "Från" date that is more than two days from a date printed twice gives way to that date, shown yellow. A Z number is kept as read. | S | `z_avrakning_test`, on a phone |
| FR-87 | A Z number read with a 2 for its Z is suggested with the Z only when the newest saved report of that shape starts with that Z prefix and the number follows on by 0 to 31; a till saved with plain numbers is never changed. | C | `z_learning_test`, on a phone |
| FR-88 | Only a paper taken in one photo gets a second reading (straightened or enlarged); a paper photographed in parts is not read again photo by photo (it took many seconds per photo and did not help). A second reading is never kept when ML Kit's mean confidence for it is more than 0.03 below the first reading. Turned photos are smoothed (linear). | S | `second_reading_gate_test`, on a phone |
| FR-89 | Rows that the photos did not take in are added from the Bokföringsunderlag only when the rows then make up the day's sales; each is marked and a note asks for overlapping photos. A total without öre among amounts with öre, or smaller than a row with a category, is never taken as the total, and card or cash is never worked out below zero. Of two readings, one that lost rows is never preferred. | M | `z_gap_photos_test`, on a phone |
| FR-90 | In "I delar", from the second photo on, the bottom of the previous photo's paper (about four rows) lies faded at the top of the live camera, so the next photo can start with the same rows. The app does not check the alignment. | S | `paper_tail_test` (the strip), on a phone |

### 4.5 Data protection and administration

| ID | Requirement | Pri | Verified by |
|---|---|---|---|
| FR-38 | The app can be locked with a 4–6 digit PIN, with growing waits after wrong attempts and a 2-minute grace after leaving the app. | M | `pin_lock_test` |
| FR-39 | Fingerprint unlock is optional; the PIN always remains as fallback. | S | `biometric_lock_test` |
| FR-40 | A wrong PIN shakes the dots and vibrates. | C | Manual |
| FR-41 | Automatic encrypted backup to a folder chosen by the user, after each change (at most one per day, last three kept), with a password the user writes down. | M | `export_test`, `storage_test` |
| FR-42 | A backup can be sent to a cloud service through the share menu and restored on a new phone (also from the first screen). | M | `export_test` |
| FR-43 | The app is activated with an offline-verifiable code (Ed25519 signature check); without activation records can be viewed but not created. The old test code `0000` was removed on 2026-11-17. | M | `license_test` |
| FR-44 | The first-run wizard sets company name, form, categories with moms, and Z-report line rules. | M | Manual |
| FR-45 | Settings are grouped, searchable, and include theme (Auto, Ljust, Mörkt), rounding, reminders, learned fields, storage and the user guide. | M | Manual |
| FR-46 | A first-run tour highlights the main parts of the app and can be shown again. | C | Manual |
| FR-47 | Company names, categories and own company names are editable; the company's own name is never used as supplier. | M | `own_company_test` |
| FR-49 | Any scan whose first reading has doubts (a key field missing or uncertain, rows that do not add up) is read a second time when that can help: a tilted photo is turned by the measured tilt, and small print (median line height under 26 px) is enlarged two times; the better reading is kept. The waiting screen shows a progress bar and the step. Applies to invoices, Z-reports, online sales and payslips. | S | `z_layout_test`, `reading_doubts_test` (doubt counts); the second reading itself: Manual |
| FR-50 | Before the SIE file is sent, the owner can open "Förhandsvisa SIE" and see every verification the file will hold: series and number, date, text, each account with debit and credit, a balance check per verification and in total. The lines are the ones the file is built from. | S | `result_sie_test`, `sie_preview_test` |
| FR-48 | The app looks for a newer release once a day (switch in Inställningar), shows a card on Översikt, and on request downloads the APK and hands it to Android's installer; data is kept. Off in a Google Play build. | S | `app_update_test` (release parsing, download); installer step Manual |

### 4.6 Activation order and the owner's key app

| ID | Requirement | Pri | Verified by |
|---|---|---|---|
| FR-55 | In Inställningar → Aktivering the owner can order an activation. The company name and organisation number come from Företag; the organisation number must pass the check digit. The order goes to the app owner through a Firestore channel (anonymous sign-in, nothing else is sent). | M | `activation_order_test` |
| FR-56 | An order starts a one-week trial, once per pair of normalised company name and organisation number (a hash of the pair is the key on the server). A second order for the same pair gives no new trial. | M | `activation_order_test` |
| FR-57 | A trial or an activation belongs to the company in Företag: changing the name or the number makes it inactive (status mismatch) until restored, and the fields are locked while it applies. | M | `activation_order_test`, `license_test` |
| FR-58 | The code that the owner sends back for an order activates the app by itself the next time it is opened, or at once on "Kontrollera nu". Entering a code by hand stays possible. Once activated, the app asks at most once a day (with internet) for the newest code sent to its own orders (Firestore rule: a phone may list only orders with its own uid) and takes it when it differs, also with an earlier last day. | M | `activation_order_test` |
| FR-59 | The key app Quee Nycklar is locked by a 4-digit PIN (3 free tries, then waits of 30 s to 1 h) and optional fingerprint, again after 30 s in the background. | M | `lock_test` (key app) |
| FR-60 | The Z-report reader pairs amounts read on the line above their names (categories and card/cash) and says so; photos of one long receipt are joined so the part seen in two photos counts once; Grand total and Bokföringsunderlag are never the day's sales. Payment terms "Kontant" on a paper suggest Kontant as the payment method. | M | `z_layout_before_test` |
| FR-60 | In Quee Nycklar the owner signs in once, sees the orders (Ny, Betald, Skickad, Avslagen), marks one paid, and only then creates the signed code, which is sent to the customer's app; the code can also be copied. Orders never activated are deleted after 30 days. Activated customers are listed under Kunder, sorted by name in letter groups with search on name or org number; each can get a new code with another last day ("Ändra"), and is deleted when two days have passed after its last valid day. The APK is signed with one fixed key (GitHub secrets), so updates install over the old app. | M | `cloud_test` (key app), Manual |
| FR-61 | The in-app user guide opens in the app from pre-cut picture slices (no PDF is rendered on the phone) with a contents list that jumps to a chapter. | S | `guide_assets_test`, Manual |
| FR-62 | A month, quarter, half-year or year can be picked directly in a window that opens under the period's name. | S | Manual |
| FR-63 | A business without a cash register can say so; no Z-report is then expected, shown or reminded about. | S | `no_till_year_end_test` |
| FR-64 | The overview lists the settings the app needs that are not filled in, each opening its page. | S | Manual |
| FR-65 | The accountant package that ends the financial year is marked and lists the documents the owner must add. | S | `no_till_year_end_test` |
| FR-66 | The review and manual-entry pages have a calculator with percent in the title bar, exact to the öre, whose result can be copied. | S | `calculator_test` |
| FR-67 | History shows one year at a time, folded by the month of the document. | S | Manual |
| FR-68 | A badly read Z-report row is shown by the name of the closest field the owner set up that counts the same way. | S | `z_field_name_test` |
| FR-69a | An invoice the owner sent is registered as income (scan, import or typed): a receivable on the invoice date with output VAT per rate, and bank against the receivable when marked paid. It is never booked as a cost. | M | `sales_invoice_test` |
| FR-69b | A scanned or imported invoice with the owner's organisation number outside the buyer block is asked about (income or cost) before the form opens. | M | `own_invoice_test` |
| FR-69c | A Svenska Spel redovisning can be typed in by hand, and game weeks are never suggested as a delivery partner. | S | `phone_papers_test` |

## 5. Non-functional requirements

| ID | Requirement | Verified by |
|---|---|---|
| NFR-01 | **Accuracy:** money calculations are exact (integer öre); moms is computed as `gross × r / (100 + r)` with rates in basis points; rounding rules are fixed and tested. | `money_vat_test` |
| NFR-02 | **Privacy:** no analytics, no ads, no network use unless the user turns on online analysis, a backup share or similar. Data and backups are encrypted at rest where stored by the app. | Review F-14; Manual |
| NFR-03 | **Offline:** every core function works without internet, including activation checks. | Manual |
| NFR-04 | **Traceability:** every record keeps source (scan, manual, online), whether it was edited, and an audit history. | `repository_test` |
| NFR-05 | **Usability:** layouts must work with the phone's font-size setting and in bright and dim light; both light and dark themes are first-class; touch targets at least 48 dp. | Review F-07, F-08 (open) |
| NFR-06 | **Data safety on update:** an APK update keeps all data; the database upgrades from any older version. | `repository_test`; gap G-3 in 04 |
| NFR-07 | **Performance:** scanning to review screen should feel immediate on a mid-range phone. | Not measured |
| NFR-08 | **Maintainability:** analysis has no warnings and all tests pass before a release; CI enforces both. | CI |
| NFR-09 | **Portability:** domain logic is plain Dart with no platform dependency. | Review F-16 |

## 6. User stories and acceptance criteria

**US-01 – Register a supplier invoice.** *As an owner, I want to photograph an invoice and check what the app read, so I do not have to type it.*
Acceptance: given a clear photo, when I tap Skanna, the app opens a review with date, supplier, total, moms and due date filled in; fields it is unsure about are orange; I can change any field; saving is only possible after I tap "Godkänn och spara"; the invoice then appears in Utgifter on its due date.

**US-02 – Register the day's sales.** *As an owner, I want to scan the Z-report, so the day's sales are in the books.*
Acceptance: the business date comes from the report; each line is shown with the category and moms rate it counts as; a total that differs from the report's total is shown with "Ändra belopp", "Skanna igen" or "Spara ändå".

**US-03 – Know what to pay.** *As an owner, I want to see unpaid invoices, so I pay on time.*
Acceptance: Översikt and Utgifter show count, sum, number overdue and the next due date; the card is yellow inside my reminder period and red when something is overdue.

**US-04 – Give the accountant clean data.** *As an owner, I want one file for my accountant, so they do not retype anything.*
Acceptance: Resultat offers "SIE-fil till redovisaren" by e-mail or save; the file contains verifikationer for the period and imports without errors in common accounting software.

**US-05 – Understand the month.** *As an owner, I want a monthly report and a yearly overview, so I see how the business does.*
Acceptance: Månad shows one row per day and totals; År shows each month; both show result before and after estimated tax and calculated moms, clearly labelled as estimates.

**US-06 – Pay salary correctly.** *As an owner, I want to register a payslip, so wages count as a cost.*
Acceptance: employee, payout date, bruttolön, arbetsgivaravgift and preliminär skatt are stored; cost appears as Löner and Sociala avgifter on the payout date; no moms is calculated.

**US-07 – Keep data safe.** *As an owner, I want my data protected and backed up, so a lost phone does not lose my books.*
Acceptance: I can set a PIN and fingerprint; automatic backup writes an encrypted file to my chosen folder; the app warns on Översikt when automatic backup is off and shows the last backup time; I can restore on a new phone.

**US-08 – Start without help.** *As a new customer, I want a guided start, so I know what to do first.*
Acceptance: after the setup wizard a tour points out Översikt, Skanna, Försäljning, Utgifter, Rapporter and Inställningar; an empty Översikt tells me to scan my first document.

**US-09 – Correct a mistake.** *As an owner, I want to fix or remove a wrong record, so reports are right.*
Acceptance: I can edit or delete a record after confirmation; the change is listed in its history.

**US-10 – Match bank payments.** *As an owner, I want to match my bank file with unpaid invoices, so I do not mark each one by hand.*
Acceptance: the app proposes matches with exactly equal amounts; nothing changes until I confirm; the file is not kept.

## 7. Traceability summary

All "Must" requirements have either an automated test or a manual checklist item in the test plan (03). Requirements with only manual verification: FR-01, FR-02, FR-03, FR-09, FR-11, FR-17, FR-19, FR-24, FR-35, FR-44, FR-45, FR-46. NFR-07 is not measured. See 04 for the gaps this implies.
