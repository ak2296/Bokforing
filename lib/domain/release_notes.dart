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
  ReleaseNote(62, '18 december 2026', 'Tydligare sidor', [
    ('Översikt:', 'Att göra visar bara det som brådskar. Inställningar som saknas ligger under Kom igång längst ner.'),
    ('Att betala:', 'summan ligger nu i Kommande betalningar. Tryck på den för att se fakturorna.'),
    ('Inställningar:', 'Redovisning och Ingående balanser har en egen rubrik.'),
    ('Formulär:', 'fälten ligger i grupper med rubrik, och namnet står ovanför varje fält.'),
    ('Utskrifter:', 'tydligare rubrik med period, och text står till vänster.'),
    ('Rapporter:', 'siffrorna överst står direkt på färgen, utan rutor.'),
  ]),
  ReleaseNote(61, '18 december 2026', 'Widgetarna har fått ny design', [
    ('Att göra:', 'knappen Skanna ligger överst, och varje rad visar sitt datum.'),
  ]),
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
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
