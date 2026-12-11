# Future functions

Possible additions to the app. Nothing here is built yet. The owner picks what comes next; when a function is finished it is removed from this list. The numbers are only labels.

## Free functions

Built in the app only, with no running costs and no company needed.

### 5. Månadslås and correcting entries
- "Stäng månaden" locks a month after the moms is filed: no editing or deleting in it.
- A mistake found later is fixed with a new correcting record in the open month, with who and when; the old record stays visible.
- Basis: BFNAR 2013:2 (a computerised entry is corrected with a separate correcting entry that has its own verifikation, and a closed period is not corrected into).
- Not clear from the sources: when a saved record counts as "booked". Ask an accountant.

### 16. Restaurangrapport: an information page for the yearly alcohol report
- **What it is.** Holders of a permanent serving permit for spritdrycker, vin, andra jästa alkoholdrycker or starköl must send a *Restaurangrapport* every year (alkohollagen 9 kap. 14 § 2 st, FoHMFS 2014:5). It goes to Folkhälsomyndigheten through the e-service `rapportering.folkhalsomyndigheten.se` (login: organisation number and the password on the pre-printed form) or on paper to the municipality. Not a Skatteverket report. Period 1 January – 31 December, in by **1 March**; if the permit ends, within 30 days; report zero if there is nothing. A folköl-only holder is not covered. If it is not filed the municipality can warn (9 kap. 17 §) and finally revoke the permit (18 §).
- **File upload.** Nothing found: the regulation allows only Folkhälsomyndigheten's electronic form or the paper form. The e-service itself needs a login and was not read, so ask someone with a login whether it has an import function. Quee cannot file it.
- **Form fields** (FoHMFS 2014:5 bilaga; the 2014 form has no row for alkoholdrycksliknande preparat, but the 2020 guide mentions them, so check the current form):
  - *Normalpriser* (kr incl. moms, whole kronor): spritdryck per 1 cl, vin per 75 cl, andra jästa alkoholdrycker / starköl / folköl with the volume in cl, and egenkryddad snaps (litres made). **Left to the owner.**
  - *Omsättning* (kr incl. moms, whole kronor): Mat; Spritdrycker incl. spritdrinkar; Vin incl. vindrinkar; Andra jästa alkoholdrycker; Starköl; Folköl (if it cannot be separated it goes under Lättdrycker); Lättdrycker (up to 2,25 %); Summa. Mat: bricklunch with a light drink counts as food, staff meals do not, takeaway food does not count if it is over 10 % of the food turnover, catering counts in.
  - *Inköpta volymer* (whole litres, delivered during the year minus returns), by strength: Spritdrycker over 2,25–22,0 % and over 22,0 %; Vin over 2,25–7,0 %, 7,0–15,0 % and 15,0–22,0 %; Andra jästa alkoholdrycker the same three bands; Starköl over 3,5–5,6 % and over 5,6 %; Summa. (The band-to-drink pairing was read from garbled form text: check it on the real form.)
  - Header and signature: restaurant name, address, restaurangnummer, organisation number, year; contact person, authorised signatory, phone, e-mail, date.
  - Definitions (alkohollagen 1 kap.): folköl over 2,25–3,5 %, starköl over 3,5 %, vin includes starkvin up to 22 %, andra jästa are cider, mjöd, saké and fruit wines.
- **Plan agreed in chat (information page only, no filing).**
  - Turnover from the Z-reports, incl. moms: Mat at 12 % (served) and at 6 % (takeaway) are told apart by the VAT rate already stored on each row; the page shows the takeaway share and says which figure to write under the 10 % rule. Sprit, vin and öl come from the Z-report categories (a lump-sum "Öl" is shown as starköl with a note). Folköl and lättdrycker are not in the Z-reports, so two fields for the owner to type in, saved per year.
  - Purchases: a small form the owner fills in at each purchase: date, drink type, strength band from a list (no typed percentage), volume as "24 × 33 cl" or litres (cl, ml, l), a Retur switch (minus), optional supplier and invoice link. No prices are needed: the form wants litres only. Reading drink names and volumes from invoices automatically is judged too unreliable (names are hard to find, other items are on the same invoice).
  - The page: each form line with its value and a copy button, litres summed per band and rounded to whole litres after summing, a list of what is missing (Z-report days, unmapped rows), normalpriser and snaps shown as "fyll i själv". Optional PDF or Excel copy.
- **Open points.** Check the current official form and the band pairing; check that takeaway food really carries 6 % on the owner's Z-reports; decide whether to keep a PDF or Excel copy. No code written yet.
- **Sources.** FoHMFS 2014:5 (folkhalsomyndigheten.se, `fohmfs-2014-5.pdf`) and Folkhälsomyndigheten's *Anvisning Restaurangrapport* (2020, published on municipal sites such as umea.se).

### 17. Z-reports from the till's API
- A user whose till service has an API enters their own key once (Settings); the app fetches the day's Z-report and opens the normal review. Nothing is saved until the user confirms.
- One connection per till service. Onslip is the first to look at; whether its API gives Z-reports, and on what terms, is not checked.
- The key can be stored encrypted on the phone if the service gives each user a key. A service that gives one secret to the developer needs a server of our own.
- Sharing the till's PDF to Quee works today and stays as the way for all other tills.

## Open points on finished functions

Built and in the app; these parts are still missing or untested on a phone.

### Kontroll tab and Momsfil (built)
- Kontroll lists missing and differing Z-reports, invoices to fill in, overdue invoices and open balances, each opening where it is fixed. Still missing: possible duplicates and doubtful moms in the list.
- The moms file follows Skatteverket's page text only (no DTD or sample file was published). Upload one real month before relying on it. Rounding of the sums is not confirmed with an accountant. The owner's own figures (EU trade, import and so on) are not in the SIE file.

### App lock with PIN (built)
- Fingerprint is not built: it needs a change to Android's main activity that cannot be tested without a phone.
- The PIN is not asked before making or restoring a backup.
- There is no way back from a forgotten PIN except reinstalling and restoring a backup. Turn on automatic backup before turning on the PIN.
- The app switcher still shows the last screen (no `FLAG_SECURE`).
- Untested on a phone: the 60 seconds' grace after the file picker or the share sheet.

### Bank file import (built)
- Read only CSV, not Excel. The layout is known from a Swedbank private-account export only; a business account's file may differ, so get a sample first.
- Untested on a phone: that the picker lets the user select the bank's `.csv` file. If it greys it out, switch the picker to any file type; the parser already refuses files that are not bank CSV.
- It marks invoices paid. It does not match Swish or card deposits to Z-reports (the app does not keep payments per method).

### Avrunda utgifter (built)
- Reports round each invoice's summa and moms to whole kronor and add them up. The SIE file keeps exact amounts, so the Resultat report can differ from the SIE file by a few kronor. By design.

## Outside bookkeeping (maybe never)

### 4. Electronic personalliggare (staff register)
- Not bookkeeping: it is a staff register Skatteverket requires restaurants to keep, on paper or electronic. Most restaurants keep a paper book.
- The owner is responsible but does not have to write the entries. Each person is entered when the shift starts and ends, directly, never in advance. If only the owner, spouse and children under 16 work there, no register is needed.
- If ever built, the staff would check in themselves, for example on a shared tablet at the entrance, not the owner on his own phone.
- A software register must log who changed what and when, let Skatteverket review entries back in time, be available on the premises at an inspection, and be kept for two years after the calendar year in which the tax year ended. The rules are in 9 kap 5 § skatteförfarandeförordningen and SKVFS 2015:6; no approval process or list of approved systems was found for restaurants.

## Needs a registered company (not possible for now)

The owner has no company yet. Our rules for each, from Skatteverket's and Bolagsverket's pages:

### 11. Skatteverket's moms API
- Lets the app prepare the moms return directly in Skatteverket's service; signing still happens at Skatteverket with e-legitimation.
- The software company must have F-skatt, be registered for moms, and have no unpaid tax debt at Kronofogden (and be registered as an employer where that applies). Individual developers are not mentioned.
- Free of charge; each side bears its own costs. Apply with the form "Begär tillgång till våra API:er". The test service needs only the form. Production needs an agreement signed on Mina sidor and countersigned by Skatteverket. Processing is slow.
- Until then, the XML file under Redovisning → Momsfil till Skatteverket (built) does the job.

### 12. Payroll and AGI
- Skatteverket has a file upload and an API for AGI; the API uses the same kind of agreement as the moms API.
- The AGI file from scanned lönebesked is built (Redovisning). Benefits, absence and sick pay are not.
- Payroll rules are large and risky. Better to read lönespecifikationer and record the cost than to calculate payroll.

### 13. Bolagsverket's digital årsredovisning
- Bolagsverket takes iXBRL files through software vendors it lists, for AB under K2. Big and risky; leave to the accountant.

### 14. Live bank connection for customers
- See function 3. Enable Banking is free in its test environment and for the developer's own accounts; use for customers needs an agreement and a price per connected account and month. Payment initiation needs a licence (PISP).

## Paid functions

Need an outside service with fees, a contract or both.

### 2. Google Play and subscriptions
- Publish the app on Google Play and let Google charge and renew subscriptions, replacing the codes sent by hand.
- Costs: a one-time Google developer fee, and Google keeps a share of each subscription.

### 3. Bank connection and paying fakturor in the app
- Pay an unpaid faktura from the app: bankgiro/plusgiro, OCR and amount, as already read from the paper, are sent to the bank and approved with BankID.
- Needs a licensed partner for payment initiation under PSD2 (for example Tink, Enable Banking or Open Payments); building it without one means a licence from Finansinspektionen.
- Needs a small server of our own for the partner's secret keys (never stored in the app) and internet access in the app.
- Costs: the partner's monthly fee and a fee per payment, plus a contract and a company check.
- About a few weeks of work once the partner contract is in place.
- A free middle step is possible first: a "Betala" button that copies the payment details or shows them as a QR code for the bank app.
