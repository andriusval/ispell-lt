# Saugumo politika

Ši saugykla yra lietuviškas rašybos žodynas ir jo surinkimo įrankiai. Žodyno failuose vykdomo kodo nėra, todėl saugumo klaidų dažniausiai pasitaiko įrankiuose ir automatiniuose darbuose (GitHub Actions).

## Kaip pranešti

Saugumo klaidos neskelbkite viešame klausime. Praneškite apie ją privačiai: skirtukas **Security**, tada **Report a vulnerability** (<https://github.com/andriusval/ispell-lt/security/advisories/new>).

Nurodykite šaką arba commit'ą, failą ir žingsnius, kaip klaidą pakartoti. Stengiamės atsakyti per savaitę. Patvirtintą klaidą ištaisome prieš ją paskelbdami.

## Palaikomos versijos

Taisoma tik šaka `dev` ir naujausias `nightly` leidimas. `nightly` nėra oficialus leidimas ir kas naktį perrašomas.

## Kaip saugoma

- Užklausų tikrinimas (`tikrinimas.yml`) vykdo užklausos kodą tik su skaitymo teise ir be slaptų žetonų.
- Ataskaitos komentarą rašo atskiras workflow (`ataskaitos-komentaras.yml`). Jis užklausos kodo nevykdo, o komentaro tekste išjungia paminėjimus.
- Žetonai su rašymo teise saugykloms naudojami tik suplanuotuose ir ranka paleidžiamuose darbuose. Ataskaitos komentaro workflow gali rašyti tik užklausų komentarus. Siuntimas į pagrindinį projektą laukia savininko patvirtinimo.
- Svetimų užklausų workflow'ai paleidžiami tik savininkui patvirtinus.
- Šakų `master` ir `dev` negalima ištrinti ir perrašyti.
- Įjungta raktų paieška, raktų blokavimas stumiant, CodeQL, Dependabot įspėjimai ir actions versijų atnaujinimai.

## Tekstai ir duomenys

Į saugyklą nekeliami tekstynų ir knygų tekstai, taip pat iš jų išvesti sąrašai, kurių licencija neleidžia jų skelbti. Jei tokį failą radote, praneškite privačiai.

Jei kuri nors iš šių apsaugų neveikia, tai yra saugumo klaida. Praneškite apie ją, kaip parašyta aukščiau.
