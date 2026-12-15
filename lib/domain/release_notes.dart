/// What changed in each update, in plain Swedish for the owner. Newest first.
/// Add an entry with the next [id] for every release the owner should hear
/// about: the app shows it once after the update and lists it under
/// Inställningar → Mer → Nyheter.
class ReleaseNote {
  /// Counts up by one for each entry; the app remembers the highest it showed.
  final int id;
  final String date;
  final String title;

  /// (bold lead-in, rest of the sentence); the lead-in may be empty.
  final List<(String, String)> items;
  const ReleaseNote(this.id, this.date, this.title, this.items);
}

/// Only the latest four releases are kept: add the new entry on top and delete the oldest.
const releaseNotes = <ReleaseNote>[
  ReleaseNote(55, '15 december 2026', 'Fakturans dag i Historik', [
    ('Rätt dag överallt:', 'en faktura står nu på sin förfallodag i Historik och Senaste registreringar, som i Utgifter och rapporterna. Sparad-meddelandet nämner också rätt månad.'),
  ]),
  ReleaseNote(54, '14 december 2026', 'Månadsbeskedet utan frågan', [
    ('Kortbolagets besked:', 'appen ska nu se direkt att det är en kostnad, utan att fråga om typen.'),
  ]),
  ReleaseNote(53, '14 december 2026', 'Kortbolagets månadsbesked', [
    ('Avgifter:', 'månadsbeskedet från kortbolaget läses nu som en kostnad utan moms, med avgiftssumman och datumet.'),
  ]),
  ReleaseNote(52, '14 december 2026', 'Enklare fråga vid skanning', [
    ('Lär sig:', 'har du sparat en kostnad från leverantören förut frågar appen inte igen.'),
    ('Din försäljning?', 'när appen är osäker frågar den bara om pappret är din försäljning eller inte.'),
  ]),
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
