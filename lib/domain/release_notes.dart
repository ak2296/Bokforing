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
  ReleaseNote(71, 'Version 1.1.3', 'Uppdatering i bakgrunden', [
    ('Uppdatera:', 'hämtningen fortsätter när du lämnar Quee.'),
  ]),
  ReleaseNote(70, 'Version 1.1.2', 'Meddelanden', [
    ('Meddelande från Quee:', 'när vi har något att berätta visas det en gång när du öppnar appen.'),
  ]),
  ReleaseNote(69, 'Version 1.1.1', 'Eurokursen och fakturan', [
    ('Eurofakturor:', 'kursen hämtas nu från Riksbanken, så att omräkningen fungerar.'),
    ('Din faktura:', 'skriv eget OCR-nummer eller meddelande för betalningen.'),
    ('Balans:', 'Ingående balanser kan öppnas och ändras direkt från sidan.'),
  ]),
  ReleaseNote(68, 'Version 1.1.0', 'Skriv fakturor i appen', [
    ('Ny faktura:', 'skriv ut, spara som PDF eller mejla. Försäljningen sparas samtidigt, och en betald faktura blir ett kvitto.'),
    ('Eurofakturor:', 'räknas om till kronor, och momsen på EU-köp kommer med.'),
    ('Betaldatum:', 'står det på fakturan räknas den den dagen.'),
    ('Årets sista paket:', 'har nu underlag för inkomstdeklarationen.'),
    ('Övrigt:', 'mindre ändringar, förbättringar och felrättningar.'),
  ]),
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
