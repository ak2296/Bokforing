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
  ReleaseNote(65, '20 december 2026', 'Enklare lönebesked', [
    ('Anställd:', 'börja skriva namnet, så fylls formuläret i från förra lönen.'),
    ('Uträkning:', 'arbetsgivaravgiften räknas efter ålder, och skatten skriver du i procent eller kronor.'),
    ('Till den anställde:', 'skriv ut, spara som PDF eller mejla lönebeskedet, i ny design.'),
    ('Skanning:', 'fler sorters lönebesked går att läsa.'),
    ('Retur/kredit:', 'appen sätter minus själv när du skriver beloppet.'),
  ]),
  ReleaseNote(64, '19 december 2026', 'Årsbokslutet på rätt plats', [
    ('Årets sista paket:', 'balansräkning, avskrivningsplan och lånplan följer bara med här.'),
    ('Rapporter:', 'balansunderlag och inkomstdeklaration visas för årets sista period.'),
    ('Att betala:', 'skatt och moms som inte markerats betald ligger kvar från tidigare perioder.'),
    ('Obetalda fakturor:', 'listan i årets sista paket går efter förfallodagen.'),
  ]),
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
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
