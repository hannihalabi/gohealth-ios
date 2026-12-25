import Foundation

/// One version of the app as the patient sees it: its build number, the day it came and what changed, in plain Swedish.
struct AppRelease: Identifiable, Equatable {
    let build: Int
    /// yyyy-MM-dd
    let date: String
    let title: String
    let changes: [String]
    var id: Int { build }
}

/// The app's versions, newest first. For every new version, add it on top here and raise CURRENT_PROJECT_VERSION in
/// the project to the same build. Tests/AppVersionsTests.swift checks that the two agree.
enum AppVersions {
    static let releases: [AppRelease] = [
        AppRelease(build: 54, date: "2026-12-25", title: "Leme ser månader och mat", changes: [
            "Leme kan svara om hela månader, enskilda dagar och hur en månad står sig mot den förra, inte bara de senaste 7 dagarna.",
            "Leme bedömer det du äter: dina fotade måltider, hur de står sig mot rekommendationen och hur de hänger ihop med dina nätter.",
            "Leme får se mer än förut, så du väljer på nytt vad som får följa med dina frågor.",
        ]),
        AppRelease(build: 53, date: "2026-12-25", title: "Leme får liv", changes: [
            "Leme är omritad, med lockar, hårband och ett stort leende. Hon andas, ser sig om, tittar upp när hon tänker och rör på munnen när hon svarar.",
            "Fliken Leme har stjärnorna som ikon.",
        ]),
        AppRelease(build: 52, date: "2026-12-25", title: "Leme och träning hemma", changes: [
            "Hälsobetyg är borta. I stället finns Leme, som du chattar med om träning, sömn, återhämtning och mat. Du väljer själv om dina värden får följa med frågan.",
            "Fysisk aktivitet har fått Träning: sju pass på 7 till 12 minuter med kroppsvikt, hantlar eller kettlebell, där en figur visar varje övning.",
            "Svep i sidled mellan Fysisk aktivitet, Återhämtning och Grounding, som nu är en egen del. Återhämtning har inga dagliga mål längre.",
            "Intag kräver ett enda tryck: fotografera måltiden, så analyseras och sparas den av sig själv.",
            "Vp(natt) heter nu Nattpuls och Vp(dag) heter Dagspuls. Hjärnan visar BDNF i stället för andning, med en pil uppåt när du har nått dagens HPₘ.",
        ]),
        AppRelease(build: 51, date: "2026-12-25", title: "Måltidsbilder, Vp(natt) och Vp(dag)", changes: [
            "Analysen av måltidsbilder är ombyggd. Svarar inte den första AI-modellen tar en andra vid, bilden finns kvar om något går fel, och felen säger vad du kan göra.",
            "En bild från biblioteket får den tid då den togs, så gårdagens middag hamnar på gårdagen. Analysen räknar nu också alkohol och koffein.",
            "Vilopuls är nu två värden: Vp(natt), snittpulsen medan du sover, och Vp(dag), den lugnaste halvtimmen medan du är vaken.",
            "Nytt under Intag: Kosten och natten. Maten jämförs med sömnen och Vp(natt) natten efter, och efter 14 nätter visas de mönster som håller.",
        ]),
        AppRelease(build: 50, date: "2026-12-25", title: "AI-analys: nivåer för sömnen", changes: [
            "Sömnen bedöms i tre nivåer: bra från 7 timmar, på gränsen från 6 och behöver förbättras under 6.",
            "REM och djupsömn är bra eller på gränsen. Forskningen säger inte säkert vad som är för lite.",
            "Tiden med låg puls visas i timmar och minuter i analysen.",
        ]),
        AppRelease(build: 49, date: "2026-12-25", title: "AI-analys, test", changes: [
            "Under Mer finns en testsida för AI-analysen. Välj en påhittad person och se hur Claude förklarar värdena.",
            "Kriterierna avgör vad som är bra. AI:n förklarar bara, och texten kontrolleras innan den visas.",
            "Inga av dina egna värden skickas.",
        ]),
        AppRelease(build: 48, date: "2026-12-25", title: "Mätvärden i hjärnan", changes: [
            "Hjärnan på Återhämtning visar nu bara det klockan har mätt: sömn i snitt, REMavg och djupsömn hittills i år, och HRV, vilopuls och andning de senaste sju dagarna.",
            "Grönt är bra eller normalt för dig, orange avviker och grått är inte mätt. Tryck på ett värde för att se vad det jämförs med.",
            "Lugn puls heter nu LPₘ, Low Pulse/minute, och visas i minuter. Målet är detsamma: 720 minuter är 12 timmar.",
            "PPₘ heter nu HPₘ, High Pulse/minute. Pulsen per kilometer heter Puls/km.",
        ]),
        AppRelease(build: 47, date: "2026-12-24", title: "Din karta", changes: [
            "Distans öppnar med en karta där dagens väg ritar upp sig själv. En ring visar hur långt du behöver gå: dit och hem igen når du målet.",
            "Appen känner igen när du går, cyklar eller åker buss, tåg och bil. Blev det fel trycker du på resan och väljer rätt.",
            "Varje dag blir en egen form. Alla visar allt du har gått, och Nytt räknar vägar du inte har gått förut.",
            "Du slår själv på kartan under Distans. Dina vägar sparas bara i den här iPhonen.",
        ]),
        AppRelease(build: 46, date: "2026-12-24", title: "REM i centrum", changes: [
            "Natten spelas upp av sig själv, lugnare och om och om igen. Hela huvudet skiftar färg och rörelse med sömnen. Dra i diagrammet eller tryck på det för att hoppa i natten.",
            "REM-sömn har fått ett eget avsnitt: REMavg, sju nätter uppbyggda av sina REM-pass, andel av sömnen och längsta REM i sträck. Tryck på en natt för att se just den.",
            "Nattens mål heter nu Gårdagens sömn.",
        ]),
        AppRelease(build: 45, date: "2026-12-24", title: "Återhämtning per månad och år", changes: [
            "Återhämtning visar Månadens resultat som en kalender. Tryck på en dag för att se hur långt du kom med sömn, Grounding, lugn puls och HRV.",
            "Årets resultat visar hela året som ett hjul. Tryck på en månad för att se vad den består av.",
        ]),
        AppRelease(build: 44, date: "2026-12-24", title: "Sömn i nytt ljus", changes: [
            "Sömn öppnar med en sovande hjärna som visar nattens stadier. Tryck på Spela natten eller dra fingret längs diagrammet och se vilken del av hjärnan som arbetar.",
            "Nattens mål visas som staplar: sömntid, REM och vaken tid. REMavg för de senaste sju nätterna står under.",
            "Nytt är Sömnkalender med poängen för varje natt och Sömnår med hela året som ett hjul. Tryck på en natt eller månad för att se mer.",
            "Översikterna för 7 nätter, 4 veckor och 1 år finns kvar under Alla nätter, längst ner på sidan.",
        ]),
        AppRelease(build: 43, date: "2026-12-22", title: "Nya mål för sömn och puls", changes: [
            "Sömn ger 100 poäng vid minst sju timmars sömn, minst två timmar REM och under 30 minuter vaken tid. REMavg visar snittet för registrerade nätter med sömnstadier.",
            "Lugn puls når sitt mål efter tolv timmar per dag med puls mellan 40 och 70 slag/min. Samma mål används i återhämtningsindex.",
            "PPₘ/km visar uppskattad medelpuls per hel kilometer gång eller löpning. Målet för pulsminuter är oförändrat.",
        ]),
        AppRelease(build: 42, date: "2026-12-21", title: "Rättvisare mål på Återhämtning", changes: [
            "Ett mål som klockan inte har mätt räknas inte längre som noll. Det visas blekt och lämnas utanför dagens procent.",
            "Målet Vilopuls heter nu Lugn puls, eftersom det räknar timmar. Ligger din egen vilopuls högt eller lågt anpassas gränserna efter den.",
            "Är dagens HRV eller vilopuls inte mätt än visar återhämtningen gårdagens, och det står att den är från igår.",
        ]),
        AppRelease(build: 41, date: "2026-12-21", title: "Hela året i ett hjul", changes: [
            "Aktivitetsår på Fysisk aktivitet visar årets månader som ett hjul, i samma färger som kalendern. Den streckade linjen går där grönt börjar.",
            "Tryck på en månad så delas den upp i de fem målen, och kalendern ovanför byter till den månaden.",
        ]),
        AppRelease(build: 40, date: "2026-12-21", title: "Samma siffra överallt", changes: [
            "Aktivitetskalendern räknar nu på samma fem mål som Dagens mål: steg, energi, distans, PPₘ och träning. Dagens siffra är därför densamma i mätaren, i Dagens mål och i kalendern.",
            "Tryck på en dag i kalendern för att se alla fem målen. Äldre dagar är omräknade och kan ha fått en annan siffra.",
            "Aktivitet i jämförelsen med återhämtning räknas på samma sätt.",
        ]),
        AppRelease(build: 39, date: "2026-12-21", title: "White noise i Grounding", changes: [
            "Appen väljer dagens ljud på Grounding: ibland ett kapitel, ibland tio minuter white noise. Hela ljudet fyller målet.",
            "När du trycker på play öppnas en helskärm med tre steg: hörlurar på, blunda och tyst omkring dig. Mikrofonen mäter om det är tillräckligt tyst. Inget ljud sparas.",
            "Under white noise följs pulsen varje sekund om klockan sänder den via Bluetooth. Efteråt ser du om pulsen sjönk, vilket kan tyda på att vagusnerven aktiverades.",
        ]),
        AppRelease(build: 38, date: "2026-12-21", title: "Dagen i kalendern", changes: [
            "Tryck på en dag i Aktivitetskalendern så laddas dagens aktivitetsindex upp, med steg, aktiv energi och träning.",
            "Senaste 7 dagarna och den förklarande texten under kalendern är borttagna från Fysisk aktivitet.",
        ]),
        AppRelease(build: 37, date: "2026-12-20", title: "Klarare färger och PPₘ", changes: [
            "Dagens mål på Återhämtning har klarare färger, och staplarna på båda flikarna har fått en mjuk toning.",
            "Pulsminuter heter nu PPₘ. Det är fortfarande minuter med puls över 130.",
        ]),
        AppRelease(build: 36, date: "2026-12-20", title: "Renare Återhämtning", changes: [
            "Hjärnan på Återhämtning tar mindre plats, så att Dagens mål syns direkt.",
            "Rubriken, färgstaplarna och raden om dagens kapitel är borttagna. Kapitlen hittar du genom att trycka på Grounding i Dagens mål.",
        ]),
        AppRelease(build: 35, date: "2026-12-20", title: "Hologrammet är tillbaka", changes: [
            "Hjärtat och lungorna på Fysisk aktivitet är åter ett genomskinligt hologram av fina punkter, i samma stil som hjärnan på Återhämtning.",
            "De nya formerna är kvar: hjärtat har tydligare kontur och kamrar, och lungorna har rätt storlek mot hjärtat och andas mjukt.",
        ]),
        AppRelease(build: 34, date: "2026-12-20", title: "Verkligare hjärta och lungor", changes: [
            "Hjärtat på Fysisk aktivitet är ritat på nytt, med kamrar, kroppspulsåder och lungartär som på ett riktigt hjärta. Strecken över hjärtat och punkterna som visade blodets väg är borta.",
            "Lungorna har rätt storlek mot hjärtat, omsluter det och andas mjukt i din takt.",
            "Bilden tar mindre plats, och rubriken Ditt kretslopp idag är borttagen.",
            "Aktivitetskalendern ligger direkt under Dagens mål. Rutan Trend är borttagen. Utvecklingen för varje mål finns kvar när du trycker på målet.",
        ]),
        AppRelease(build: 33, date: "2026-12-18", title: "Snabbare Aktivitet", changes: [
            "Aktivitet öppnar direkt när du trycker på fliken och ligger kvar där du var när du kommer tillbaka.",
            "Hjärtat, lungorna och hjärnan står stilla i stället för att snurra. Tryck på ett värde, som Maxpuls eller Amygdala, så vrids bilden dit och delen hamnar stor i mitten. Tryck igen för att gå tillbaka.",
            "Hologrammen drar mycket mindre kraft. Hjärtat slår, lungorna andas och blodet strömmar som förut.",
        ]),
        AppRelease(build: 32, date: "2026-12-17", title: "Enklare Grounding", changes: [
            "Grounding visar nu bara hjärnan, spelaren, vad varje område gör och kapitlen.",
            "Hjärnans områden laddar inte längre upp i procent. Varje område tänds när dess fjärdedel av kapitlet är lyssnad.",
            "Det du tränar förklarar vad området gör och varför lyssnande och tacksamhet hjälper det.",
            "Vad är grounding, Idag, Svit, Personbästa, Grounding över tid, Veckodagar och Lyssnande är borttagna.",
        ]),
        AppRelease(build: 31, date: "2026-12-17", title: "Grounding med kapitel", changes: [
            "Grounding har nu nio kapitel ur Stoisk morgondisciplin, på engelska: om morgonen, tacksamhet, självprat, kroppen, fokus, visualisering, stillhet och avsikt, och en avslutning.",
            "Dagens mål är ett helt kapitel, lyssnat från början till slut samma dag med ljudet på. Pausar du fortsätter kapitlet där du slutade.",
            "Hjärnans fyra områden tänds i takt med kapitlet. Varje kapitel visar vilka områden det riktar sig mot, och hjärnan vrids dit när du startar det.",
            "Andningsklippet är borttaget.",
        ]),
        AppRelease(build: 30, date: "2026-12-16", title: "Hjärtat och lungorna i siffror", changes: [
            "Kretsloppet på Fysisk aktivitet visar nu hjärtats värden till höger: maxpuls idag överst, pulsminuter, HRV och vilopuls längst ner. Lungornas värden står till vänster: andningsfrekvens i snitt, VO₂ max och syremättnad.",
            "Hjärtat i bilden slår i din vilopuls och lungorna andas i din takt. Tryck på ett värde för vad det betyder och dess historik.",
            "Pulsminuter räknas nu som minuter med puls över 130, med målet minst tio minuter om dagen.",
            "Artärer och Vener har inga etiketter längre.",
        ]),
        AppRelease(build: 29, date: "2026-12-16", title: "Enklare Återhämtning", changes: [
            "Återhämtningen visas nu som en cirkel uppe till höger på hjärnan. Tryck på den för HRV, vilopuls och sömn.",
            "Sömnen finns bakom Sömn-stapeln i Dagens mål, med nätterna, stadierna och hur många nätter som nådde sju timmar.",
            "Grounding tränar fyra områden: amygdala, prefrontala barken, vagusnerven och insula. Känsel är borttagen.",
            "Hologrammen har ingen svepande scanningslinje längre.",
        ]),
        AppRelease(build: 28, date: "2026-12-15", title: "Kretsloppet på Fysisk aktivitet", changes: [
            "Fysisk aktivitet öppnar nu med hjärtat, lungorna och de stora kärlen i 3D. Hjärtat slår för Pulsminuter, lungorna andas och fylls av Träning och visar VO₂ max, blodet strömmar ut i artärerna för Energi och tillbaka i venerna för Steg.",
            "Uppe till höger en cirkel för hela dagens mål.",
            "Hologrammen vrider sig själva och går inte längre att vrida med fingret, så att skrolla alltid skrollar.",
        ]),
        AppRelease(build: 27, date: "2026-12-15", title: "Hologram först på Aktivitet", changes: [
            "Fysisk aktivitet öppnar med en 3D-kropp som går. Hjärtat slår för Pulsminuter, benen lyser för Steg, armarna för Träning, bålen glöder för Energi och banan runt fötterna fylls för Distans.",
            "Återhämtning öppnar med Grounding-hjärnan och en genväg till dagens grounding.",
            "Dagens mål ligger under hologrammet på båda flikarna.",
        ]),
        AppRelease(build: 26, date: "2026-12-15", title: "Grounding och hjärnan", changes: [
            "Nerver heter nu Grounding. Tryck på stapeln för en roterande 3D-hjärna i samma stil som avataren på Hem.",
            "Amygdala, prefrontala barken, vagusnerven, insula och känselbarken tänds en i taget medan dagens tio minuter fylls. Tryck på ett område för vad det gör.",
            "Kort om vad grounding är, med övningen 5-4-3-2-1.",
        ]),
        AppRelease(build: 25, date: "2026-12-15", title: "Dagens mål för återhämtningen", changes: [
            "Under Återhämtning finns nu Dagens mål för nervsystemet: Sömn, Nerver, Vilopuls och HRV. Sömn har flyttat hit från Fysisk aktivitet.",
            "Nerver: lyssna tio minuter om dagen. Bara riktig uppspelning med ljud räknas. Material om tacksamhet och stoicism kommer; tills dess finns ett andningsklipp.",
            "Vilopuls: åtta timmar om dagen med puls mellan 40 och 70. HRV: minst ditt eget normala.",
        ]),
        AppRelease(build: 24, date: "2026-12-12", title: "Passets puls i detalj", changes: [
            "Tryck på ett träningspass i pulsgrafen så växer det ut till en egen graf med varje mätning, pulszonerna som färgfält och toppen markerad.",
            "Snitt, högsta puls, pulsminuter och tid i zoner gäller då bara passet. Dra i grafen för att läsa av pulsen vid en viss tid.",
        ]),
        AppRelease(build: 23, date: "2026-12-12", title: "Pulsminuter i stället för Trappor", changes: [
            "Under Dagens mål ersätts Trappor av Pulsminuter: minuter med förhöjd puls, där hög puls räknas dubbelt. Målet är 30 om dagen.",
            "Tryck på stapeln för pulsen under dagen som en kurva, tid i varje pulszon och pulsen under varje träningspass.",
        ]),
        AppRelease(build: 22, date: "2026-12-09", title: "Trappor får en egen sida", changes: [
            "Tryck på Trappor under Dagens mål: dagen som en ring mot 10 våningar, din svit av dagar över målet och dina personbästa.",
            "Våningar över 30 dagar, 12 veckor eller 12 månader, veckodagar, aktivitetsnivåer och hur högt du gått i år.",
        ]),
        AppRelease(build: 21, date: "2026-12-09", title: "Distans får en egen sida", changes: [
            "Tryck på Distans under Dagens mål: dagen som en ring mot 8 km, din svit av dagar över målet och dina personbästa.",
            "Distansen över 30 dagar, 12 veckor eller 12 månader, dina mest aktiva veckodagar och aktivitetsnivåer, som för Steg och Energi.",
        ]),
        AppRelease(build: 20, date: "2026-12-09", title: "Energi får en egen sida", changes: [
            "Tryck på Energi under Dagens mål: dagen som en ring mot 500 kcal, din svit av dagar över målet och dina personbästa.",
            "Aktiv energi över 30 dagar, 12 veckor eller 12 månader, dina mest aktiva veckodagar och aktivitetsnivåer, som för Steg.",
        ]),
        AppRelease(build: 19, date: "2026-12-09", title: "Steg får en egen sida", changes: [
            "Tryck på Steg under Dagens mål: dagen som en ring mot 10 000, din svit av dagar över målet och dina personbästa.",
            "Steg över 30 dagar, 12 veckor eller 12 månader, dina mest aktiva veckodagar och hur dagarna fördelar sig på aktivitetsnivåer.",
        ]),
        AppRelease(build: 18, date: "2026-12-09", title: "Träning får en egen sida", changes: [
            "Tryck på Träning under Dagens mål: veckan och dagen som ringar, din svit av veckor med 150 minuter och dina personbästa.",
            "Minuter per vecka, fördelningen mellan träningsformer, löptempot över tid och de senaste passen.",
            "Pass hämtas nu ett år bakåt från Apple Hälsa.",
        ]),
        AppRelease(build: 17, date: "2026-12-08", title: "En penna ritar blodsockerkurvan", changes: [
            "Grafen för de senaste 24 timmarna står still från första stund; efter en kort paus ritar en penna kurvan från vänster.",
            "Blodsocker och Kost byts direkt, utan att sidorna tonar in i varandra.",
        ]),
        AppRelease(build: 16, date: "2026-12-08", title: "Blodsockerkurvan ritas in", changes: [
            "När du öppnar Blodsocker ritas kurvan för de senaste 24 timmarna in mjukt från vänster, medan målområdet ligger stilla bakom.",
        ]),
        AppRelease(build: 15, date: "2026-12-07", title: "Samma blodprover överallt", changes: [
            "Hälsobetyg läser blodproverna från organen. Värden utanför referens syns även där och räknas mot betyg A.",
            "I testprofilen kommer meddelanden och notiser från läkaren du valde.",
            "Hälsobetyg använder hela skärmen även på resultatsidan, så klockan inte hamnar mörk på den lila bakgrunden.",
        ]),
        AppRelease(build: 14, date: "2026-12-06", title: "Månadskalender för aktivitet", changes: [
            "I Dagens mål visar strecket var du är: det börjar längst ned och följer stapeln uppåt.",
            "Aktivitetskalendern visar en hel månad i taget, grön för höga dagar och orange för låga, och du kan bläddra till tidigare månader.",
        ]),
        AppRelease(build: 13, date: "2026-12-06", title: "Fysisk aktivitet och återhämtning", changes: [
            "Aktivitet har två delar: Fysisk aktivitet och Återhämtning, för en vecka eller en månad.",
            "Ett aktivitetsindex visar vad steg, energi och träning ger, med trend, stegstaplar och en aktivitetskalender.",
            "Ett återhämtningsindex från HRV, vilopuls och sömn visar hur kroppen hämtar sig, mot aktiviteten dag för dag och på en balanskarta.",
        ]),
        AppRelease(build: 12, date: "2026-12-06", title: "Nyckeltal i ett hjul", changes: [
            "DH4-frågan finns i Vitaminer och mineraler. Ett ja gäller hela dagen och fyller hjulet.",
            "Blodsockrets nyckeltal visas i ett hjul mot målen, och nivåer, GMI, jämnhet och risk på färgade skalor.",
        ]),
        AppRelease(build: 11, date: "2026-12-06", title: "DH4 fyller på", changes: [
            "Intag har en ny symbol: en pil och ett blad ner i en skål.",
            "Svarar du ja på DH4-frågan visar appen vitaminer och mineraler och fyller på dem med det tabletten ger.",
            "Hjulet visar alltid det du faktiskt fått i dig: maten, och DH4 de dagar du tagit den.",
        ]),
        AppRelease(build: 10, date: "2026-12-06", title: "Intag och blodsocker", changes: [
            "Kost heter nu Intag och har två delar: Kost och Blodsocker.",
            "Blodsocker visar värdena från sensorn på vänster axel: just nu, dygnet, tid i målområdet, alla nyckeltal, dygnsprofilen och hur varje måltid påverkar blodsockret.",
            "Intag frågar varje dag om du har tagit din DH4. Under Kost jämför du Utan DH4 och Med DH4 och ser vad tabletten tillför.",
            "Blodsockret ingår i Hälsobetyg.",
        ]),
        AppRelease(build: 9, date: "2026-12-05", title: "Kost", changes: [
            "Fotografera en måltid så uppskattar AI vad som finns på tallriken, portionerna och näringen. Du justerar innan du sparar.",
            "Se dagen, alla vitaminer och mineraler mot de nordiska näringsrekommendationerna och veckan mot förra veckan.",
            "Kosten får ett eget kostbetyg som också ingår i Hälsobetyg.",
            "Aktivitet visar dagens mål och veckan, och sömnen har en egen sida med sömnstadier och sömnpoäng.",
        ]),
        AppRelease(build: 8, date: "2026-12-04", title: "Nytt Hälsobetyg", changes: [
            "Hälsobetyg börjar med din kropp som ett hologram och en knapp för att starta scanningen.",
            "Scanningen går igenom all din hälsodata. Efteråt väljer du att se 1 vecka, 1 månad eller hittills i år.",
        ]),
        AppRelease(build: 7, date: "2026-12-04", title: "Version och testperiod", changes: [
            "Under Mer ser du vilken version du har och vad som är nytt i varje version.",
            "En testversion visar hur många dagar som är kvar innan appen behöver installeras om.",
        ]),
        AppRelease(build: 6, date: "2026-12-04", title: "Sömn per natt", changes: [
            "Sömnen räknas per natt, med samma regel som i vårdportalen.",
            "Varje natt visas med båda dagarna, till exempel tors–fre, i stället för ”i natt”.",
        ]),
        AppRelease(build: 5, date: "2026-12-04", title: "Synk i bakgrunden", changes: [
            "Dina mätningar skickas till vårdteamet automatiskt, även när appen inte är öppen.",
            "De senaste mätningarna skickas först när du öppnar appen.",
            "Steghistoriken fortsätter där den slutade utan att skicka samma dygn två gånger.",
        ]),
        AppRelease(build: 4, date: "2026-12-02", title: "Steg från Garmin", changes: [
            "När du bär din Garmin-klocka räknas klockans steg före telefonens.",
        ]),
        AppRelease(build: 3, date: "2026-11-30", title: "Steg per dygn", changes: [
            "Dina steg skickas som en summa per dygn från Apple Hälsa.",
        ]),
        AppRelease(build: 2, date: "2026-11-25", title: "Hälsobetyg och chatt", changes: [
            "Hälsobetyg A–E, med val av period och en genomgång av kroppen.",
            "Chatta med vårdteamet och boka eller avboka en tid.",
            "Logga in med en kod via e-post eller med lösenord.",
            "Röntgensvar och vaccinationer från vårdteamet.",
        ]),
        AppRelease(build: 1, date: "2026-11-21", title: "Första testversionen", changes: [
            "Mätvärden och historik från Apple Hälsa.",
            "Dela dina dagliga steg med vårdteamet om du vill.",
            "Mätningarna skickas till vårdteamet och skickas igen om nätet var borta.",
        ]),
    ]

    /// The installed app's version and build, "1.0.0" and 7.
    static func installed(_ bundle: Bundle = .main) -> (version: String, build: Int?) {
        let info = bundle.infoDictionary ?? [:]
        return (info["CFBundleShortVersionString"] as? String ?? "–", (info["CFBundleVersion"] as? String).flatMap { Int($0) })
    }

    static func release(build: Int?) -> AppRelease? {
        releases.first { $0.build == build }
    }

    /// "4 dec 2026"
    static func dayName(_ date: String, calendar: Calendar = .current) -> String {
        let parts = date.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, let day = calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
        else { return date }
        return SwedishDate(calendar: calendar).text(day, "d MMM yyyy")
    }
}

/// How long Apple lets this test version run. An app installed from Xcode carries the provisioning profile that allows
/// it on this phone, and it stops opening when the profile expires: 7 days with a free developer account, a year with
/// a paid one. An App Store or TestFlight version has no such profile, and then there is no test period to show.
struct TestPeriod: Equatable {
    let created: Date
    let expires: Date

    /// The test period of the installed app, nil outside a test version.
    static let current: TestPeriod? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return parse(profile: data)
    }()

    /// The profile is a signed envelope around a property list; the dates are read from the list inside it.
    static func parse(profile data: Data) -> TestPeriod? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let list = try? PropertyListSerialization.propertyList(from: data.subdata(in: start.lowerBound..<end.upperBound), format: nil),
              let profile = list as? [String: Any],
              let created = profile["CreationDate"] as? Date,
              let expires = profile["ExpirationDate"] as? Date,
              expires > created else { return nil }
        return TestPeriod(created: created, expires: expires)
    }

    /// Calendar days until the day it stops, 0 on its last day and below 0 after it.
    func daysLeft(now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: expires)).day ?? 0
    }

    /// The share of the period left, from 1 when installed to 0 when it stops.
    func remaining(now: Date) -> Double {
        min(max(expires.timeIntervalSince(now) / expires.timeIntervalSince(created), 0), 1)
    }

    /// Its last two days, when the patient should get a new version installed.
    func isEndingSoon(now: Date, calendar: Calendar) -> Bool {
        daysLeft(now: now, calendar: calendar) <= 1
    }

    /// "3 dagar kvar", "1 dag kvar", "Sista dagen" or "Testperioden har gått ut".
    func headline(now: Date, calendar: Calendar) -> String {
        if now >= expires { return "Testperioden har gått ut" }
        switch daysLeft(now: now, calendar: calendar) {
        case ...0: return "Sista dagen"
        case 1: return "1 dag kvar"
        case let days: return "\(days) dagar kvar"
        }
    }

    /// "Slutar mån 7 dec kl. 13:25", or "i dag kl. 13:25" and "i morgon kl. 13:25" when it is that close.
    func ending(now: Date, calendar: Calendar) -> String {
        let format = SwedishDate(calendar: calendar)
        let time = "kl. " + format.text(expires, "HH:mm")
        if now >= expires { return "Slutade \(format.day(expires)) \(time)" }
        switch daysLeft(now: now, calendar: calendar) {
        case ...0: return "Slutar i dag \(time)"
        case 1: return "Slutar i morgon \(time)"
        default: return "Slutar \(format.day(expires)) \(time)"
        }
    }

    /// "7 dagar", or "ett år" with a paid developer account.
    var length: String {
        let days = Int((expires.timeIntervalSince(created) / 86_400).rounded())
        return days >= 360 ? "ett år" : days == 1 ? "1 dag" : "\(days) dagar"
    }
}

/// Swedish dates whatever the phone's language: the app is in Swedish.
private struct SwedishDate {
    let calendar: Calendar
    func text(_ date: Date, _ pattern: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "sv_SE")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = pattern
        return formatter.string(from: date).replacingOccurrences(of: ".", with: "")
    }
    /// "mån 7 dec"
    func day(_ date: Date) -> String { text(date, "EEE d MMM") }
}
