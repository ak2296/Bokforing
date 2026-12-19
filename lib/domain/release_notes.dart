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
  ReleaseNote(63, '19 december 2026', 'En månad på alla sidor', [
    ('Samma månad:', 'välj månad på Försäljning, Utgifter eller Rapporter, så visar de andra samma månad.'),
    ('Rapporter:', 'datumet ligger överst, och Månad, Kvartal, Halvår och År under flikarna.'),
    ('Obetalda:', 'en cirkel på Översikt visar antalet, röd om någon har förfallit. Tryck för summan.'),
    ('Arbetsgivare:', 'knappar för filen och kontaktpersonen, på samma sätt som för momsen.'),
    ('Lagerlista:', 'följer med redovisarpaketet bara vid årets början och slut, märkt Ingående eller Utgående.'),
    ('Årets sista paket:', 'obetalda fakturor listas automatiskt, räknad kassa skriver du in, och varje plus lägger till en fil.'),
  ]),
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
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
