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
  ReleaseNote(51, '14 december 2026', 'Inkomstdeklarationen överst', [
    ('Skatteverket:', 'under övriga deklarationer ligger inkomstdeklarationen nu före periodisk sammanställning.'),
  ]),
  ReleaseNote(50, '14 december 2026', 'Lättare ingående balanser', [
    ('SIE-fil:', 'hämta alla ingående balanser i ett tryck från redovisarens eller det gamla programmets fil.'),
    ('Kassa:', 'räkna kontanterna i dag, så räknar appen ut vad som fanns på startdagen.'),
    ('Inventarier:', 'saknar du förra årets värde räknar appen från inköpspris och år.'),
    ('Varulager:', 'räkna ihop vara för vara på en egen sida. Listan sparas medan du skriver, går att få som PDF eller Excel och följer med i Redovisarpaketet.'),
    ('Fler rader:', 'Byggnad och mark och Annan fordran bland tillgångarna.'),
    ('Nytt företag:', 'ett val för dig som inte hade något på startdagen.'),
    ('Insättning på banken:', 'ny rad under Skanna, Fyll i själv, när du lämnar in kontanter.'),
    ('Månadsväljaren:', 'bara själva månaden öppnar väljaren. Resten av raden bläddrar bakåt eller framåt.'),
    ('Svenska Spel:', 'kan nu fyllas i för hand under Skanna, Fyll i själv. Onlineförsäljning föreslår inte längre Svenska Spel som partner.'),
    ('Mörkt läge:', 'texten på Spara momsfilen och Spara filen går att läsa.'),
    ('Skanna-knappen:', 'ljuset runt den är tunnare.'),
  ]),
  ReleaseNote(49, '14 december 2026', 'Ny Skanna-sida', [
    ('Överst:', 'Importera fil och Fyll i själv ligger bredvid varandra.'),
    ('Nederst:', 'de två skanningsknapparna har en egen yta, nära tummen.'),
  ]),
  ReleaseNote(48, '14 december 2026', 'Månadsväljare, kassaregister och årsbokslut', [
    ('Välj månad:', 'tryck på månadens eller periodens namn, så öppnas en ruta med månader, kvartal eller år.'),
    ('Ingen kassa:', 'stäng av Jag har kassaregister under Företagsuppgifter, så väntar appen inga Z-rapporter.'),
    ('Att göra:', 'visar med ett kugghjul vilka inställningar som saknas och öppnar rätt sida.'),
    ('Årsbokslut:', 'årets sista redovisarpaket är märkt och säger vilka underlag du själv behöver skicka med.'),
    ('Redovisarpaket:', 'varje rad visar hur klar den är, och du bockar i vad som ska med.'),
    ('Kontroll:', 'grupperad efter Z-rapporter, fakturor, balans och bank.'),
    ('Kameran:', 'Hela eller I delar och Auto är brytare bredvid avtryckaren.'),
    ('Z-rapport:', 'en otydligt läst rad får namnet på det närmaste fältet under Fält på Z-rapport.'),
    ('Kalkylator:', 'ikonen uppe till höger på sidan där du kontrollerar uppgifterna, med procent.'),
    ('Historik:', 'välj år; raderna ligger vikta per månad.'),
    ('Felsökningsfilen:', 'för en Z-rapport innehåller den också dina kategorier och Z-fält.'),
    ('Tillbaka:', 'telefonens bakåtknapp går till Översikt i stället för att stänga appen.'),
    ('Försäljningsfaktura:', 'skanna eller fyll i fakturor du skickat till kunder. De räknas som försäljning, med moms, och markeras Betald när pengarna kommit in.'),
    ('Importerad fil:', 'står ditt organisationsnummer som avsändare frågar appen om det är din egen faktura, alltså en intäkt.'),
    ('Skanna-sidan:', 'ny layout. Onlineförsäljning skannas med Skanna, och appen frågar vad det är.'),
  ]),
  ReleaseNote(47, '13 december 2026', 'Kameran och adressen', [
    ('Kameran:', 'tryck på texten i bilden så ställer kameran in skärpa och ljus där. Auto uppe till höger tar bilden själv när dokumentet är stilla och skarpt. Det är av tills du slår på det.'),
    ('Suddig bild:', 'blir den första bilden mjuk tar kameran upp till två till direkt efter och behåller den skarpaste (inte med blixt på Auto eller På). Liten text förstoras efter hur hög texten är, i stället för en fast storlek.'),
    ('Företagskortet:', 'adress, postnummer och postort har egna fält och syns på kortet. Filerna till Skatteverket läser adressen därifrån.'),
    ('Påminnelser:', 'arbetsgivardeklaration och moms som är beräknade och inte markerade som betalda påminner dig några dagar före och på sista dagen. Moms syns också i Att göra och Kommande betalningar. Datumen följer Skatteverkets regler för månad, kvartal och år (helgdagar räknas inte).'),
    ('Efter bilden:', 'en lista visar stegen när appen läser dokumentet, med en grön bock på varje klart steg.'),
    ('Kom igång:', 'ett stegband överst med klara steg du kan trycka på för att gå tillbaka, och Tillbaka-knappen går ett steg i stället för att stänga appen. Adress, postnummer och postort kan fyllas i redan här.'),
    ('Saknad Z-rapport:', 'en dag öppnar Skanna direkt från Översikt, flera öppnar Kontroll, där varje dag öppnar Skanna.'),
    ('Utseende:', 'Per anställd i två rader med skatt och avgift till höger, Kontroll i en gul nyans som går att läsa, mer luft kring knapparna i SKV och Bokslut och ovanför Skriv ut.'),
  ]),
  ReleaseNote(46, '12 december 2026', 'SKV: Skatteverket på ett ställe', [
    ('Ny flik SKV:', 'ersätter Moms, bredvid Redovisning. Fyra knappar: Moms, Arbetsgivare, Övrigt och Betalningar.'),
    ('Övrigt:', 'EU-försäljningen (periodisk sammanställning) som fil, och inkomstdeklarationen som SRU-filer: bilagan NE för enskild firma, INK2, INK2S och INK2R för aktiebolag. Aktiebolaget kan boka beräknad skatt på årets resultat (8910/2512). Allt är provat i Skatteverkets testtjänst, och du ser bara det som hör till din företagsform.'),
    ('Översikt:', 'under månadens kort finns Att göra (förfallna räkningar, arbetsgivardeklaration, Z-rapporter som saknas, fakturor som saknar uppgifter) och Kommande betalningar för 30 dagar. De syns bara när något väntar.'),
    ('Perioden:', 'ett band under flikarna för alla flikar: Månad och År på Period, och Månad, Kvartal, Halvår och År på de andra.'),
    ('Arbetsgivare:', 'kontroller före filen, summor per anställd, månadens fil och ett arbetsgivarunderlag som PDF, Excel och utskrift.'),
    ('Betalningar:', 'vad som ska betalas, Skatteverkets bankgiro, ditt OCR-nummer och beloppet att kopiera, och vad du har betalat, med rapport.'),
    ('Markera som betald:', 'på moms och arbetsgivardeklaration, med datum och belopp du skriver själv. Betalningen bokförs från banken, så banksaldot och skulderna stämmer, och den finns i SIE-filen. Ta bort frågar först.'),
    ('Bankfilen:', 'Betalningar från bank hittar betalningar till Skatteverket som är lika stora som det som ska betalas.'),
    ('Redovisning:', 'moms- och arbetsgivarfilerna har flyttat från SIE-kortet till SKV. Redovisarpaketet får Arbetsgivarunderlag och Betalningar till Skatteverket.'),
    ('Period:', 'raden Total försäljning är mörkare grön än Skriv ut-knappen. Sparade filer har datum i namnet.'),
  ]),
  ReleaseNote(45, '11 december 2026', 'Arbetsgivardeklaration', [
    ('Ny fil:', 'under Redovisning räknar appen månadens arbetsgivaravgifter och skatt från lönebeskeden och gör filen till Skatteverket.'),
    ('Filnamn:', 'momsfilen och arbetsgivarfilen har dagens datum i namnet.'),
  ]),
  ReleaseNote(44, '11 december 2026', 'Redovisning, Jämför år och Inställningar', [
    ('Redovisning:', 'ny plommonfärg, mindre knapp för Redovisarpaket, och en rad per rapport. Tryck på raden för PDF, Excel eller Skriv ut.'),
    ('Jämför år:', 'nya diagram: staplar per månad och skillnaden mot året före.'),
    ('Inställningar:', 'företagskortet överst öppnar företagets val, sök öppnas i en ruta och utseende väljs med tre ikoner.'),
    ('Skanna och Översikt:', 'Visa alla finns vid Senast registrerat på Skanna. Listan på Översikt är borttagen.'),
    ('Period:', 'en Skriv ut-knapp under tabellen.'),
  ]),
  ReleaseNote(43, '11 december 2026', 'Inställningar', [
    ('Sök och utseende:', 'två ikoner uppe till höger. Sök med egna ord, till exempel skatt eller lösenord.'),
    ('Korten:', 'varje kort visar vad det innehåller och öppnas på samma sida när du trycker på det.'),
    ('Nya platser:', 'originalbilder och lagring ligger under Data, analys online under Utgifter och skanning, integritet under Säkerhet och aktivering under Appen. Mer är delat i Hjälp och Appen.'),
  ]),
  ReleaseNote(42, '11 december 2026', 'Bankfil i camt.053', [
    ('Bankfil:', 'förutom CSV kan du nu välja en camt.053-fil (XML), kontoutdraget som många banker har för företag. Gäller Mot bank, Matcha betalningar och Hämta från bankfil.'),
  ]),
  ReleaseNote(41, '11 december 2026', 'Z-rapportens namn', [
    ('Z-rapport:', 'på ett lite snett foto hamnar varje namn ihop med sitt eget belopp, inte med raden under.'),
    ('Z-rapport:', 'en rad med säker kategori visas med kategorins namn (Drycka), inte med det otydligt lästa ("Dychu").'),
    ('Bokföringsunderlag:', 'fler fellästa belopp rättas, så raderna stämmer med dagens summa.'),
    ('Avläst text:', 'knappen Kopiera avläst text är borta. Texten finns redan i felsökningsfilen.'),
    ('Pappersguiden:', 'texten löper runt bilderna, snabbguiden står på baksidan och inga sidor är tomma.'),
  ]),
  ReleaseNote(40, '10 december 2026', 'Inkomster, inte bara Z-rapporter', [
    ('Kassa denna månad:', 'Kontant in och Kort och Swish in är inkomster, även Svenska Spel. Att erhålla räknas som inkomst med kort, så raderna går ihop med Bank / kort netto.'),
    ('Mot bank:', 'rutan heter nu Mot bank även på Försäljning, och sidan heter Försäljning mot bank.'),
    ('Kassarapport:', 'Svenska Spels veckor finns med, så summan stämmer med Kassa denna månad.'),
  ]),
  ReleaseNote(39, '10 december 2026', 'Bättre avläsning', [
    ('Svenska Spel:', 'redovisningen läses även när kameran delar ord, läser ATT ERHÁLLA med á eller ett O i stället för en nolla.'),
    ('Svenska Spel:', 'kallas inte längre onlineförsäljning. Skanningen frågar om Svenska Spel-redovisning, och rapporterna visar en egen rad för Svenska Spel.'),
    ('Z-rapport:', 'datumet hittas även när ett bindestreck saknas i "2026-12 08".'),
  ]),
  ReleaseNote(38, '10 december 2026', 'Aktiveringen följer med', [
    ('Aktivering:', 'ändrar säljaren sista dagen för din aktivering, längre eller kortare, hämtar appen den nya koden själv. Den kontrollerar en gång om dagen när telefonen har internet.'),
  ]),
  ReleaseNote(37, '10 december 2026', 'Svenska Spel och moms på onlineförsäljning', [
    ('Svenska Spel:', 'skanna veckans redovisning för spelautomaten med knappen för onlineförsäljning. Er andel räknas som försäljning utan moms, inte i Z-rapporten. Summa kontanter räknas i kassan och Att erhålla (plus) eller Att inbetala (minus) i banken. Datumet är Skapad, och dagen Tillhanda kontrolleras mot bankfilen under Z-rapporter mot bank.'),
    ('Onlineförsäljning:', 'välj momssatsen du säljer med (0, 6, 12 eller 25 %). Appen kommer ihåg den för varje partner till nästa gång. Visar pappret momsen används den som den står. Annars räknas momsen ur beloppet, som inte ändras: med 6 % är momsen 5,66 kr på 100 kr. Betalningar du redan har sparat ändras inte.'),
    ('Skanna-knappen:', 'ljuset runt knappen går lika fort hela vägen runt, även i hörnen.'),
  ]),
  ReleaseNote(36, '6 december 2026', 'Z-rapporter och foton i skugga', [
    ('Z-rapport:', 'ett otydligt foto av bokföringsunderlaget läses bättre. Ett i som står för en etta, mellanslag mitt i ett belopp och en försäljningsrad vars belopp lästes fel men vars momsrad stämmer ger nu rätt rader. Rader utan namn får sin kategori från kontot.'),
    ('Skanna:', 'när du har dragit hörnen till papperets kanter används hela papperet, även den del som ligger i skugga. Förut kunde en skuggad del skäras bort.'),
  ]),
  ReleaseNote(35, '6 december 2026', 'Användarguiden med nya bilder', [
    ('Användarguide:', 'bilderna av Översikt, Försäljning, Utgifter och Rapporter visar appen som den ser ut nu, med Att betala, momsen i det gröna kortet, prickarna för Z-rapporter och de fem delarna under Rapporter.'),
  ]),
  ReleaseNote(34, '6 december 2026', 'Prickar för Z-rapporter, och mer', [
    ('Försäljning:', 'pumpan i Översikt är borta. I stället visar prickar uppe till höger i det gröna kortet på Försäljning månadens dagar. En orange prick har Z-rapport, en ring saknar den och ett streck är en stängd dag. Tryck på prickarna för att se hur långt månaden har kommit.'),
    ('Allt är betalt:', 'när inga fakturor väntar visar sidan Att betala en medalj mitt på sidan.'),
    ('Sparat och skickat:', 'när du sparar momsfilen, SIE-filen eller paketet till redovisaren visas en kort bild: mynt i en låda, ett papper i en pärm eller papper i en kartong.'),
    ('Klar för Skatteverket:', 'lönebesked räknas inte längre som fakturor som saknar uppgifter. Saknas något visar mätaren vad du ska göra, och fakturaraden öppnar listan.'),
    ('Utgifter:', 'kortet Att betala ligger nu under det gröna kortet, lika litet som Z-kortet på Försäljning.'),
    ('Z-rapport:', 'namnlistan när du rättar en rad visar dina fält på Z-rapporten, inte kategorierna. Ett foto där vänsterkanten är avskuren läses nu ur bokföringsunderlaget, och kort och kontant läses även när namnen är otydliga.'),
    ('Ingående balanser:', 'för Bank kan du trycka Hämta från bankfil och välja bankens CSV-fil. Saldot den dag balansen gäller fylls i. Börjar filen senare står det vilken dag beloppet gäller. Filen sparas inte.'),
    ('Skanna:', 'knappen säger nu faktura, kvitto eller Z-rapport. Översiktens diagram heter Försäljning & utgifter, och meddelandet om dagar räknar bara dagar fram till i dag.'),
  ]),
  ReleaseNote(33, '5 december 2026', 'En pumpa som växer, och mer', [
    ('Översikt:', 'uppe till höger i det gröna kortet växer en pumpa under månaden. Den börjar som ett frö och blir större och mer orange för varje dag med Z-rapport. Stängda dagar räknas inte. Tryck på pumpan för att se hur många dagar som är klara.'),
    ('Månaden klar:', 'har varje öppen dag förra månaden en Z-rapport får du veta det en gång, med månadens försäljning.'),
    ('Dagar i rad:', 'under pumpan står hur många öppna dagar i rad som har Z-rapport. Stängda dagar bryter inte raden.'),
    ('Efter sparad Z-rapport:', 'meddelandet säger hur många av månadens öppna dagar som är klara.'),
    ('Klar för Skatteverket:', 'under Rapporter → Moms visar en mätare vad som är klart inför momsen: perioden slut, Z-rapport för alla öppna dagar, rapporter som stämmer och ifyllda fakturor.'),
    ('Räkningar:', 'knappen heter nu Att betala. När den sista är betald står det kort Inga räkningar väntar, och under Utgifter visar kortet Inga obetalda fakturor en mogen pumpa.'),
    ('Året i korthet:', 'i januari visar Översikt förra året: bästa månad, starkaste veckodag, antal dokument och hur många timmar du minst har sparat. Stänger du kortet ligger det en vecka till under Jämför år, och fälls ut när du trycker.'),
    ('Inlärda fält:', 'överst står hur mycket Quee har lärt sig av dina rättningar.'),
  ]),
  ReleaseNote(32, '5 december 2026', 'Ny ikon, ny skanna-knapp och moms i Översikt', [
    ('Skanna:', 'knappen längst ner på Skanna-sidan har fått en ny form, med en orange ikon och ett ljus som långsamt går runt kanten. Har du stängt av animationer i telefonen står ljuset still.'),
    ('Ny ikon:', 'appikonen har fått renare former och en mörkare orange ring, och Q:ets svans är nu en pumpaskaft. Quee betyder pumpa.'),
    ('Översikt:', 'den beräknade momsen står nu längst ner i det gröna kortet, med antal dokument under. Ett minus betyder att du får tillbaka moms.'),
  ]),
  ReleaseNote(31, '4 december 2026', 'Z-rapport på A4 och dina egna namn', [
    ('Utskrift på A4:', 'en Z-rapport utskriven från kassans webbsida har två spalter. De läses nu var för sig, så kort och kontant byter inte plats och raderna per varugrupp kommer med.'),
    ('Dina regler:', 'ett otydligt namn jämförs nu även med namnen under Fält på Z-rapport. Läses "Drycka" som "Drychu" och räknar du Drycka som Konfektyr, hamnar raden där.'),
    ('Siffror som lästs som bokstäver:', 'ett G, O eller C mitt i ett belopp eller en tid läses som 0, och en tid utan kolon läses ändå, så dagen blir rätt.'),
    ('Dagens summa:', 'ett belopp utan moms tas inte längre för dagens summa.'),
  ]),
  ReleaseNote(30, '3 december 2026', 'Z-rapport på svagt tryck', [
    ('Otydliga namn:', 'namn som "Mul" eller "Ioak" jämförs nu med alla dina kategorier på en gång, och varje kategori används bara en gång. Stämmer momsen per momssats, eller är bara liknande bokstäver förväxlade, fylls det i. Det fungerar även på rapporter utan bokföringsunderlag. Annars föreslås det i gult. Kontrollera mot pappret.'),
    ('Rätt dag:', 'börjar rapporten på kvällen, efter förra stängningen, och slutar nästa kväll föreslås dagen den slutade. Den är gul så att du kontrollerar den.'),
    ('Returer:', 'har något lämnats tillbaka räknas dagen efter returen, när kort och kontant visar det. Saknas bokföringsunderlag får du veta beloppet och drar av det på rätt rad.'),
    ('Dagens summa:', 'går den inte att läsa tas den från kort plus kontant när raderna stämmer med den.'),
    ('Rätt typ av papper:', '"Z -RAPPORT" med mellanslag blir inte längre en faktura. Är appen osäker får du välja.'),
    ('Felsökningsfilen:', 'innehåller nu även kamerans egen bild.'),
  ]),
  ReleaseNote(29, '3 december 2026', 'Välj namn när du redigerar', [
    ('Redigera:', 'namnen på raderna går nu att välja ur listan även när du redigerar en sparad Z-rapport, inte bara direkt efter skanningen.'),
  ]),
  ReleaseNote(28, '2 december 2026', 'Förfallodatum från betalningsvillkor', [
    ('Förfallodatum:', 'står inget förfallodatum på fakturan men betalningsvillkor gör det, till exempel "30 dagar netto" eller "Betalas inom 10 dagar", räknas förfallodatumet fram från fakturadatumet. Det märks gult så att du kontrollerar det. Dagar för anmärkningar och reklamationer räknas inte.'),
  ]),
  ReleaseNote(27, '2 december 2026', 'Namn på Z-rapportens rader', [
    ('Förskjutna rader:', 'tappar en rad i bokföringsunderlaget sitt belopp hamnade raderna under på fel kategori, till exempel Dryckas belopp på Mat. Momsraderna visar nu vilket belopp som hör till vilken kategori, så beloppen hamnar rätt.'),
    ('Välj namnet:', 'har en rad på Z-rapporten fått fel namn trycker du på namnet och väljer en av dina kategorier. Raden räknas då som den kategorin. Det avlästa namnet finns kvar först i listan, och ett namn du väljer lärs aldrig in som regel.'),
  ]),
  ReleaseNote(26, '30 november 2026', 'Fält på Z-rapport', [
    ('Inlärning:', 'när du väljer kategori för en rad sparas namnet nu först när det kommer tillbaka på en senare rapport. Feltolkade namn, med siffror, tecken eller många ord, sparas aldrig, så listan under Fält på Z-rapport fylls inte längre med skräp.'),
    ('PDF-filer läses hela:', 'en delad PDF eller PNG läses nu på vit bakgrund. Tidigare lästes bara text i grå rutor, så nästan alla fält blev tomma.'),
    ('Spara felsökningsfil:', 'under Avläst text när du granskar en skanning. Filen innehåller bilden, den avlästa texten och raderna med positioner. Läser appen fel, skicka filen till oss så rättar vi det.'),
    ('Prickar som fallit bort:', 'läser telefonen "Avhamtning" i stället för "Avhämtning" räknas raden ändå rätt, utan att något behöver läras in.'),
    ('Inlärda fält:', 'rader som appen har lärt sig från dina Z-rapporter visas nu där, under Z-rapportens rader. Fält på Z-rapport visar bara de fält du själv har lagt in. Feltolkade namn som redan hade sparats tas bort en gång.'),
  ]),
  ReleaseNote(25, '30 november 2026', 'Leverantör på kontoutdrag', [
    ('Leverantör:', 'står ditt eget företag med ditt organisationsnummer överst, som på ett kontoutdrag från kortinlösaren, föreslås det inte längre som leverantör.'),
  ]),
  ReleaseNote(24, '30 november 2026', 'Säkrare läsning av Z-rapporter och kvitton', [
    ('Z-rapporten:', 'läses raderna dåligt räknas de fram ur bokföringsunderlaget och används när de stämmer med dagens försäljning. Z-numret blir inte längre årtalet, och kort och kontant kontrolleras mot dagens försäljning.'),
    ('Snabbare:', 'en rapport tagen i delar läses inte längre om bild för bild. Det tog lång tid och gav inte bättre resultat.'),
    ('Liggande bild:', 'ett papper fotograferat på bredden vänds nu rätt, inte upp och ner.'),
    ('Kvitton och fakturor:', 'summa i en tabell läses även när rubrikerna står tätt, "Mottaget Kontant" ger Kontant även på skrynkligt papper, "Betalning med kort" på en kontantnota ger kort, moms som står långt från sin rubrik hittas, och "393.00-kr" läses inte som minus.'),
  ]),
  ReleaseNote(23, '29 november 2026', 'Färger i Kontroll', [
    ('Kontroll:', 'grön när allt är klart, gul när en Z-rapport, bankfil eller annat underlag saknas, lila när en faktura ska fyllas i, röd när något inte stämmer, till exempel en Z-rapport som skiljer sig eller en kortinsättning som inte hittades i banken.'),
  ]),
  ReleaseNote(22, '29 november 2026', 'Bankfil och Rapporter', [
    ('Bankfil:', 'en bankfil som du läser in på Försäljning eller Utgifter kontrolleras nu mot både Z-rapporterna och fakturorna. Båda sidorna visar resultatet.'),
    ('Rapporter:', 'Kontroll är nu första fliken.'),
    ('Kameran:', 'tar nu bilder i telefonens högsta upplösning, så att liten text blir skarpare. Blixten står på Auto från början.'),
    ('Läsning:', 'en andra läsning som telefonen är mindre säker på används inte längre. Z-rapporter utskrivna på A4, där beloppet står långt från namnet, paras ihop rätt.'),
    ('Kvitton:', 'en summa i en tabell, med Summa som sista kolumn, läses nu, och momsen ur kolumnerna.'),
  ]),
  ReleaseNote(21, '28 november 2026', 'Utskrift i liggande format', [
    ('Skriv ut:', 'förhandsvisningen öppnas nu på liggande A4, så att rapporten fyller hela sidan.'),
  ]),
  ReleaseNote(20, '28 november 2026', 'Sidfoten i rapporter', [
    ('Quee-märket:', 'månads-, period-, års-, kassa-, kontroll- och resultatrapporten samt Att känna till har en liten logga och ”med Quee, bokföringsappen” längst ner.'),
    ('Utan märke:', 'momsunderlag, verifikationslista, huvudbok, saldobalans, resultat- och balansräkning och planerna har bara datum längst ner.'),
  ]),
  ReleaseNote(19, '28 november 2026', 'Z-rapporten: stabilare läsning', [
    ('Andra läsningen:', 'en läsning som tappat rader väljs inte längre. Det kunde göra resultatet sämre.'),
    ('Summan:', 'en felläst summa, som 6 kr, används inte längre, och kort eller kontant blir aldrig minus.'),
    ('Rader som saknas:', 'hämtas från bokföringsunderlaget när allt då stämmer, och märks. Tar du rapporten i delar, låt bilderna överlappa.'),
    ('Kameran i delar:', 'från bild två visas slutet på förra bilden överst i kameran, så att du ser var nästa ska börja.'),
  ]),
  ReleaseNote(18, '27 november 2026', 'Z-rapporten: avräknade belopp', [
    ('Kort och kontant:', 'står Avräkningskonto på rapporten används de beloppen, eftersom de räknar med returer och utbetalningar. Skiljer de sig från Betalmetoder får du se båda.'),
    ('Summan:', 'går dagens försäljning inte att läsa räknas den ut av avräknad kort och kontant.'),
    ('Rader:', 'momstabellen räknas inte längre som försäljning. Raderna kontrolleras mot rapportens bokföringsunderlag, som kan ge namn och rätta en felläst siffra. Rättade rader är märkta.'),
    ('Datum:', 'stämmer inte Från-datumet med rapportens andra datum föreslås det andra, i gult.'),
    ('Z-numret:', 'har du rättat en 2 till Z en gång föreslår appen Z nästa gång numret fortsätter på samma sätt.'),
    ('I delar:', 'osäkra bilder läses nu en gång till även när rapporten är tagen i delar. Det tar lite längre tid.'),
  ]),
  ReleaseNote(17, '26 november 2026', 'Kvitton med två momssatser', [
    ('Momssatser:', 'ett kvitto med både 25 % och 6 % läses nu med båda satserna, och summan tas fram när den inte går att läsa. Kontrollera alltid mot pappret.'),
    ('Kontant:', 'kvitton med växel föreslår Kontant även när texten läses utan prickar.'),
  ]),
  ReleaseNote(16, '21 november 2026', 'Rättningar', [
    ('Perioder:', 'när du byter från Månad till Kvartal, Halvår eller År och tillbaka kommer du nu tillbaka till samma månad, inte till januari.'),
    ('Försäljning:', 'en knapp, Matcha Z-rapporter mot bankfil, finns nu även på Försäljning.'),
  ]),
  ReleaseNote(15, '21 november 2026', 'Kassa, bank, delad betalning och nya flikar', [
    ('Kontant och kort:', 'Försäljning, Utgifter och Månad visar kontant och kort. På Månad finns kortet Kassa denna månad (netto).'),
    ('Mot bank:', 'tryck på Z mot bank eller Mot bank, välj en bankfil och se vilka Z-rapporter och betalningar som stämmer. Appen sparar bara ja eller nej.'),
    ('Delad betalning:', 'betalade du delvis kontant och delvis med kort trycker du på Dela upp betalningen.'),
    ('Rapporter:', 'flikarna är nu Period (Månad och År), Moms, Kontroll, Bokslut och Redovisning. Jämför år är en knapp på startsidan och jämför upp till fyra år.'),
    ('Redovisning:', 'Månadsrapport och Årsrapport finns också under Bokföringsrapporter.'),
    ('Påminnelser:', 'en kvällspåminnelse när en Z-rapport saknas, och tydligare aviseringar.'),
    ('Kontakt:', 'Quee.apps@gmail.com finns under Inställningar → Mer.'),
  ]),
  ReleaseNote(14, '20 november 2026', 'Momsfil och bättre redovisarpaket', [
    ('Momsfil:', 'under Redovisning finns Momsfil till Skatteverket. Du sparar filen och lämnar in den hos Skatteverket via Deklarera via fil. Har du siffror för EU-handel, import eller omvänd skattskyldighet kan du skriva in dem själv.'),
    ('Redovisarpaket:', 'en statusrad visar om allt är klart. Kassarapporten följer med, och ett papper Att känna till visar din redovisare vad som är öppet.'),
    ('Meddelande:', 'appen skriver ett meddelande till redovisaren åt dig. Du kan ändra texten fritt.'),
    ('Bankfil:', 'fler bankers kolumnnamn känns igen (SEB, Handelsbanken, Nordea).'),
  ]),
  ReleaseNote(13, '19 november 2026', 'Lagring snurrar inte för alltid', [
    ('Lagring:', 'om det inte går att räkna ut utrymmet får du ett besked och kan försöka igen, i stället för en snurra som aldrig slutar.'),
  ]),
  ReleaseNote(12, '19 november 2026', 'Stabilare uppdatering', [
    ('Uppdatering i appen:', 'om anslutningen är långsam eller bryts fortsätter hämtningen där den slutade, i stället för att börja om eller ge upp.'),
  ]),
  ReleaseNote(11, '19 november 2026', 'Jämförelse till samma dag', [
    ('Startsidan:', 'försäljning och utgifter jämförs nu med förra månaden fram till samma dag, så att en månad som inte är slut inte jämförs med en hel månad.'),
  ]),
  ReleaseNote(10, '19 november 2026', 'Redovisarpaket: se över och godkänn', [
    ('Gula rader:', 'tryck på en gul rad i Redovisarpaket så ser du allt som behöver ses över. Tryck på en punkt för att öppna dokumentet och rätta det.'),
    ('Godkänn:', 'vill du skicka ändå, till exempel när en Z-rapport skiljer på grund av rabatter, godkänner du det själv. Då kommer raden med i mappen.'),
    ('Z-rapporten:', 'appen föreslår kategorin även när namnet är avkortat, som Dryc.'),
  ]),
  ReleaseNote(9, '18 november 2026', 'Bättre läsning av Z-rapporter', [
    ('Belopp på raden ovanför:', 'när kameran läser beloppen en rad över namnen paras de ändå ihop rätt, både varugrupper och kort/kontant. Appen säger till att du ska kontrollera.'),
    ('Långa kvitton i delar:', 'det som syns på två bilder räknas bara en gång, även när texten lästs lite olika.'),
    ('Svårlästa kvitton:', 'rubriken för varugrupper och summan av försäljningskvitton hittas även när texten är otydlig. Grand total och bokföringsunderlag räknas aldrig som dagens försäljning.'),
    ('Kontant:', 'står det "Kontant" som betalningsvillkor föreslår appen Kontant under Betalades med (gult tills du har valt).'),
  ]),
  ReleaseNote(8, '17 november 2026', 'Kort och kontant i Z-rapporten', [
    ('Z-rapporten:', 'appen läser hur mycket som betalades med kort och kontant. Hittas bara ett av dem räknar appen ut det andra och markerar det gult.'),
    ('Bokföringen:', 'SIE-filen bokför kortdelen på företagskontot och resten på kassan.'),
    ('Redovisning:', 'ny Kassarapport med kontant och kort per dag.'),
  ]),
  ReleaseNote(7, '17 november 2026', 'Hur betalade du?', [
    ('Betalades med:', 'när ett kvitto eller en faktura är betald väljer du Bank / kort, Kontant eller Privat. Det styr vilket konto pengarna bokförs från, så kassan, banken och det du lagt ut själv stämmer för din redovisare.'),
    ('Efter skanning:', 'rutan är gul (Kontrollera) tills du har valt. Kvittot kan föreslå Kontant eller kort.'),
    ('Bankfilen:', 'fakturor med samma belopp bockas inte i förväg, och kvitton som redan är betalda med kort räknas som bokförda.'),
    ('Listan:', 'betalda poster har en grå etikett med hur de betalades.'),
    ('Balans:', 'det du betalat privat visas som egen insättning (enskild firma) eller skuld till dig (aktiebolag).'),
  ]),
  ReleaseNote(6, '17 november 2026', 'Nya flikar i Rapporter och veckokort i Utgifter', [
    ('Rapporter:', 'fem flikar i egna färger: Månad, År, Jämför (violett), Bokslut och Redovisning. Fliken har samma färg som rutan överst.'),
    ('Bokslut:', 'Resultat och Balans i samma flik. Balans visar tillgångar, eget kapital och skulder när du lagt in ingående balanser.'),
    ('Redovisning:', 'allt för din redovisare på ett ställe: Redovisarpaket, SIE-fil, bokföringsrapporter och balansunderlag.'),
    ('Utgifter:', 'fakturor och kvitton visas vecka för vecka, som Z-rapporterna.'),
    ('Försäljning:', 'onlineförsäljning har samma blå ruta som en Z-rapport, en etikett "Online" och beloppet i turkos.'),
    ('Påminnelser:', 'raden "Aviseringar i telefonen" visades två gånger. Nu en gång.'),
  ]),
  ReleaseNote(5, '17 november 2026', 'Beställ aktivering i appen', [
    ('Beställ aktivering:', 'under Inställningar → Aktivering skickar du en beställning med företagsnamn och organisationsnummer från Företag. Du får en veckas provperiod direkt.'),
    ('Koden kommer själv:', 'när betalningen är registrerad aktiveras appen av sig själv nästa gång du öppnar den. Du behöver inte klistra in något.'),
    ('Företagsuppgifter:', 'namn och organisationsnummer är låsta så länge appen är aktiv. Ändrar du dem slutar appen fungera tills du ändrar tillbaka.'),
    ('Användarguiden:', 'öppnas nu direkt och går snabbare på äldre telefoner.'),
  ]),
  ReleaseNote(4, '17 november 2026', 'Guide i appen och retur/kredit', [
    ('Användarguiden:', 'öppnas nu i appen med ett innehåll du kan trycka på för att hoppa till kapitlet.'),
    ('Retur/kredit:', 'kreditnota, returfaktura, returnota och returkvitto känns igen och dras av från utgifterna och momsen.'),
    ('Nyheter:', 'visningen efter en uppdatering väntar nu tills appen är redo, så den inte försvinner.'),
  ]),
  ReleaseNote(3, '16 november 2026', 'Redovisarpaket, balanser och perioder', [
    ('Redovisarpaket:', 'en knapp på Rapporter samlar månadsrapport, momsunderlag, verifikationslista, huvudbok, saldobalans, resultaträkning och SIE-fil. Spara som mapp, skicka med e-post eller välj papper att skriva ut.'),
    ('Perioder:', 'välj månad, kvartal, halvår eller år i Resultat och Redovisarpaket. Förvalet ställer du in under Företag → Redovisning.'),
    ('Din redovisare:', 'lägg in namn, e-post och mobilnummer. E-posten öppnas färdig med alla filer och ett sms kan förberedas efteråt.'),
    ('Ingående balanser:', 'lägg in bank, tillgångar och lån så får du en balansräkning (utkast), avskrivningsplan och lånplan.'),
    ('Rapporter:', 'ny design med en stor ruta överst i Månad, År och Resultat, och nya bokföringsrapporter.'),
    ('Nyheter:', 'den här sidan visar vad som är nytt efter varje uppdatering.'),
  ]),
  ReleaseNote(2, '16 november 2026', 'Kamerablixt, nya Jämför och påminnelser', [
    ('Blixt i kameran:', 'Av, Auto eller På. Knappen sitter uppe till höger när du skannar.'),
    ('Nya Jämför:', 'svaret först, procent och belopp, över samma månader i båda åren. Du ser största ökning och minskning och varje månad med två staplar.'),
    ('Påminnelser:', 'du ser och ändrar telefonens tillstånd för aviseringar. Utan tillstånd kommer inga påminnelser.'),
    ('Översikt:', 'diagrammet visar fem månader med bredare staplar.'),
    ('Användarguiden:', 'innehållsförteckningen går att trycka på.'),
  ]),
  ReleaseNote(1, '15 november 2026', 'Ny startsida i Inställningar', [
    ('Inställningar:', 'ny startsida med grupper, sökning och en omkopplare för ljust eller mörkt.'),
    ('Z-rapporter:', 'du ser vilka dagar som saknas och kan markera stängda dagar.'),
    ('Kostnadstyper:', 'lägg till egna kostnadstyper.'),
    ('Översikt:', 'aktiveringen och säkerhetskopian visas som ikoner uppe till höger.'),
  ]),
];

/// The id of the newest entry.
int get latestNoteId => releaseNotes.first.id;
