# 7 minutes online zetten

Ongeveer 15 minuten werk. Je doet het net als bij de mannengroep-app.

## 1. Database klaarzetten in Supabase
1. Open in Supabase het project van de mannengroep-app. Een nieuw project mag ook.
2. Ga naar **SQL Editor**, plak de hele inhoud van `supabase.sql` en klik op **Run**.
   Alles krijgt de naam `seven_...` en raakt de tabellen van de mannengroep niet.
3. Ga naar **Project Settings → API**. Kopieer de **Project URL** en de **anon**- of **publishable**-sleutel.
4. Zet die twee waarden in `config.js`. Deze sleutel is bedoeld om openbaar te zijn. De database is dicht en alleen te benaderen via de functies, die steeds naam en pincode controleren.

## 2. Op GitHub Pages zetten
1. Maak op GitHub een nieuwe repository, bijvoorbeeld `7minutes`.
2. Upload alle bestanden uit deze map. `LEESMIJ.md` en `supabase.sql` mogen mee, want daar staat niets geheims in.
3. Ga naar **Settings → Pages**. Kies bij *Source*: **Deploy from a branch**, branch `main`, map `/ (root)`.
4. Vul bij *Custom domain* `7minutes.connecting-energy.nl` in. Het bestand `CNAME` zet dit ook al klaar. Zet daarna **Enforce HTTPS** aan.

## 3. Subdomein aanmaken
Maak bij je domeinbeheerder een DNS-record aan:

| Type  | Naam   | Waarde                 |
|-------|--------|------------------------|
| CNAME | 7minutes | 1lovel1fe.github.io    |

Het kan een paar minuten tot een uur duren voordat het adres werkt.
Wil je een ander adres? Pas dan `CNAME` aan, en ook dit DNS-record.

## 4. Installeren op je telefoon
Open https://7minutes.connecting-energy.nl in je browser. Kies in het menu **Toevoegen aan startscherm** of **Installeren**.
Daarna werkt de app als een gewone app, ook zonder internet.

## Hoe de opslag werkt
- Zonder account blijft alles alleen op het eigen toestel.
- Met een account (naam + pincode van 4 tot 8 cijfers) wordt alles ook in Supabase bewaard.
  Op elk toestel waar je inlogt, heb je dan dezelfde workouts.
- Ben je offline? Dan bewaart de app wijzigingen eerst op het toestel en stuurt ze door zodra er weer internet is.
- Iedereen ziet alleen zijn eigen gegevens. Na 5 foute pincodes is een account een kwartier geblokkeerd.

## Workouts delen
Bij elke workout tik je op het deelicoon. Er zijn vier manieren:
- **Naar een andere gebruiker:** kies iemand uit de lijst. De workout verschijnt dan bij die persoon op het startscherm onder *Ontvangen*, waar hij hem kan toevoegen of weigeren. In de lijst staan alleen mensen die vindbaar zijn; dat zet je aan of uit bij Instellingen.
- **Link sturen:** een korte link voor WhatsApp, Signal of mail. Wie erop tikt, ziet de workout meteen in 7 minutes, ook zonder account.
- **Als bestand:** een `.7minutes.json`-bestandje. Je opent het in 7 minutes via het deelicoon op het startscherm, dan *Bestand kiezen*.
- **Als tekstcode:** werkt altijd, ook zonder internet.

Eigen oefeningen in een workout gaan automatisch mee.
Heb je `supabase.sql` al eerder gedraaid? Draai hem dan nog een keer voor de deelfuncties. Er gaat niets verloren.

## Pincode vergeten
In de app staat bij "Pincode vergeten?" hoe iemand jou kan bereiken (WhatsApp en/of mail, ingesteld in `config.js`).
Jij bent beheerder: bij Instellingen → Beheer zie je alle gebruikers en reset je een pincode naar een tijdelijke code.
Beheerder word je één keer met deze regel in de SQL Editor:

    update public.seven_users set is_admin = true where name_key = lower('Erwin');

## Een nieuwe versie uploaden
Vervang `index.html` en verhoog in `sw.js` het nummer van `VERSIE` (bijvoorbeeld `7min-2`).
Bij de volgende keer openen krijgt iedereen dan automatisch de nieuwe versie.
