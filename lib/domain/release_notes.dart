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
  ReleaseNote(68, 'Version 1.1.0', 'Skriv fakturor i appen', [
    ('Ny faktura:', 'skriv ut, spara som PDF eller mejla. Försäljningen sparas samtidigt, och en betald faktura blir ett kvitto.'),
    ('Eurofakturor:', 'räknas om till kronor, och momsen på EU-köp kommer med.'),
    ('Betaldatum:', 'står det på fakturan räknas den den dagen.'),
    ('Årets sista paket:', 'har nu underlag för inkomstdeklarationen.'),
    ('Övrigt:', 'mindre ändringar, förbättringar och felrättningar.'),
  ]),
  ReleaseNote(67, 'Version 1.0.1', 'Kunder som har betalat', [
    ('Bankfilen:', 'visar nu också vilka kundfakturor som har fått betalt, efter OCR, fakturanummer eller kundens namn. Du bockar i och bekräftar.'),
    ('Aktivering:', 'fyll i adress, postnummer, ort och e-post under Företagsuppgifter innan du beställer.'),
    ('Övrigt:', 'mindre ändringar, förbättringar och felrättningar.'),
  ]),
  ReleaseNote(66, 'Version 1.0.0', 'Tryggare säkerhetskopior', [
    ('Google Drive:', 'koppla en gång, så sparas en krypterad kopia i mappen Quee efter varje ändring.'),
    ('Glömt lösenordet?', 'slå på återställning under Säkerhetskopiering, så kan du få en kod till din e-post.'),
    ('Översikt:', 'ett grönt moln visar att Google Drive är kopplat.'),
    ('Mappen Quee:', 'kopian i telefonen läggs i en egen mapp.'),
    ('E-post:', 'kan nu fyllas i under Företagsuppgifter.'),
    ('Uppdatering:', 'knappen Uppdatera finns även i Inställningar efter Sök efter uppdateringar. Appen söker nu alltid själv en gång om dagen.'),
  ]),
  ReleaseNote(65, '20 december 2026', 'Enklare lönebesked', [
    ('Anställd:', 'börja skriva namnet, så fylls formuläret i från förra lönen.'),
    ('Uträkning:', 'arbetsgivaravgiften räknas efter ålder, och skatten skriver du i procent eller kronor.'),
    ('Till den anställde:', 'skriv ut, spara som PDF eller mejla lönebeskedet, i ny design.'),
    ('Skanning:', 'fler sorters lönebesked går att läsa.'),
    ('Retur/kredit:', 'appen sätter minus själv när du skriver beloppet.'),
  ]),
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
