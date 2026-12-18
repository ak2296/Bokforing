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
  ReleaseNote(60, '18 december 2026', 'Widgetar och Öppna med Quee', [
    ('Widgetar:', 'lägg Skanna eller Att göra på hemskärmen. Varje rad öppnar rätt sida.'),
    ('Skicka felsökningsfil:', 'ett tryck öppnar ett mejl till oss med filen bifogad.'),
    ('Öppna med Quee:', 'när bankfilen är nedladdad, tryck på den och välj Quee. Bankkontrollen öppnas direkt.'),
    ('Fel fil:', 'om inget i filen stämmer får du en varning, och resultatet sparas inte.'),
    ('Uppdatering i bakgrunden:', 'du kan lämna appen medan den nya versionen hämtas. Tryck på notisen för att installera.'),
  ]),
  ReleaseNote(59, '17 december 2026', 'Bankkontroll visar varför', [
    ('En bankfil, två kontroller:', 'filen kontrollerar både Z-rapporternas kort och dina kvitton och fakturor. Resultatet sparas och syns på både Försäljning och Utgifter, utan att du läser in filen igen.'),
    ('Se varför:', 'det som inte stämmer visar en kort förklaring, till exempel att insättningen är för låg, för hög eller saknas i filen.'),
    ('Kontroll:', 'fliken visar nu bara det som hör till vald månad eller period. Tryck på bankraden för att se detaljerna.'),
    ('Bifoga bankfilen:', 'i Redovisarpaketet kan du bifoga månadens bankfil och andra filer. De följer med i mappen och mejlet men sparas inte i appen.'),
    ('Avrundning:', 'moms, skatt och arbetsgivaravgift avrundas aldrig, inte ens när Avrunda utgifter är på.'),
  ]),
  ReleaseNote(58, '17 december 2026', 'Lager vid årets slut', [
    ('Räkna lagret:', 'under Inställningar → Ingående balanser räknar du lagret sista dagen på året. Det blir nästa års ingående lager.'),
    ('Rätt resultat:', 'ändringen av lagret sänker eller höjer årets varukostnad i resultatrapporten, i SIE-filen och i balansräkningen.'),
    ('Påminnelse:', 'sista veckan på året visas "Räkna lagret" under Att göra, om du har lager.'),
    ('Valfritt:', 'värdera till 97 % av inköpspriset, eller lämna ett litet lager utanför böckerna (enskild firma).'),
  ]),
  ReleaseNote(57, '16 december 2026', 'Lön kan betalas kontant', [
    ('Lönebesked:', 'välj hur lönen betalades: bank, kontant eller privat, eller dela upp den på två sätt.'),
    ('Kontant i hela kronor:', 'det som betalas kontant visas och räknas alltid i hela kronor, även när Avrunda utgifter är av.'),
  ]),
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
