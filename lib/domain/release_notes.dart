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
  ReleaseNote(57, '16 december 2026', 'Lön kan betalas kontant', [
    ('Lönebesked:', 'välj hur lönen betalades: bank, kontant eller privat, eller dela upp den på två sätt.'),
    ('Kontant i hela kronor:', 'det som betalas kontant visas och räknas alltid i hela kronor, även när Avrunda utgifter är av.'),
  ]),
  ReleaseNote(56, '16 december 2026', 'Anpassad för surfplatta', [
    ('Surfplatta:', 'flikarna ligger i en list till vänster och Översikt, Försäljning, Utgifter, Skanna och alla flikar i Rapporter visar två kolumner. Telefonen är oförändrad.'),
  ]),
  ReleaseNote(55, '15 december 2026', 'Fakturans dag i Historik', [
    ('Rätt dag överallt:', 'en faktura står nu på sin förfallodag i Historik och Senaste registreringar, som i Utgifter och rapporterna. Sparad-meddelandet nämner också rätt månad.'),
  ]),
  ReleaseNote(54, '14 december 2026', 'Månadsbeskedet utan frågan', [
    ('Kortbolagets besked:', 'appen ska nu se direkt att det är en kostnad, utan att fråga om typen.'),
  ]),
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
