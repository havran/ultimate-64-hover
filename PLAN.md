# Plán malej hry (návrh, 13. 12. 2026)

Pracovný názov **Hliadka**. Vlastná hra postavená na našom engine: sedíš v lodi,
otáčaš sa v priestore, radar ukazuje okolie, strieľaš po útočiacich lodiach, ktoré
prichádzajú vo vlnách. Cieľ: 50 FPS na Ultimate 64 v turbo režime (na obyčajnom
C64 pôjde len pomaly).

## Obrazovka

Celá obrazovka ostáva v **bitmape**, mení sa len režim: rastrové prerušenie prepne
bit multicolor v `$D016`. Text a prístroje sú v **hires** (320 px na šírku), 3D
výhľad v multicolor.

```
riadky 0-1      SKÓRE 001250   COBRA3   VZDIAL 0.8   FPS 50     hires, 2 x 40 znakov
riadky 2-18     ..........................................      multicolor, 160 x 68
                                   +                            zameriavač v strede
riadky 19-24    rýchlosť ||||     ( radar )     energia ||||    hires, 6 riadkov
```

- **3D výhľad:** 17 znakových riadkov, čiže 160 x 68 logických pixelov (teraz
  160 x 100). Stred premietania sa posunie zo y = 50 na y = 42.
- **Prečo nie znakový režim:** potreboval by vlastnú znakovú sadu v oboch VIC
  bankách a druhé nastavenie obrazovky. Hires bitmapa používa tú istú pamäť ako
  teraz, stačí zmeniť jeden register. Text sa mení zriedka, takže rýchlosť znakov
  nepotrebujeme.
- **Prepnutie bez blikania:** posledná linka textu (raster 66 na PAL) a prvá linka
  prístrojov (203) ostanú prázdne, s čiernym pozadím v oboch režimoch. Na takej
  linke nevadí, keď prerušenie príde o niečo skôr alebo neskôr, takže netreba
  stabilný raster. **V turbo režime to treba overiť na skutočnom stroji**, VICE
  turbo Ultimate nemá.
- **Radar ako v Elite:** elipsa, každá loď je bodka so zvislou čiarkou (výška nad
  alebo pod nami).
- **Prístroje a text** sa kreslia len pri zmene, ale do oboch bufferov. Mazanie a
  výplň 3D sa obmedzia na výhľad.
- **Farby:** v hires má každé políčko 8 x 8 dve farby. Dva kontakty radaru v jednom
  políčku sa o farbu pobijú. V 3D výhľade sa farby nemenia oproti dnešku.

## Ovládanie (joystick v porte 2)

| Vstup | Akcia |
|---|---|
| vľavo / vpravo | náklon (roll) |
| hore / dole | stúpanie, klesanie (pitch) |
| tlačidlo | laser |
| `,` a `.` | spomaliť, zrýchliť |
| RUN/STOP | pauza |

Medzerník dnes prepína voľný beh, v hre to ostane len ako ladiaci prepínač.

## Kľúčové technické rozhodnutie: otáčanie sveta

Dnes má každá loď tri uhly a z nich sa skladá matica. Pri hráčovi, ktorý sa nakláňa
a stúpa, sa uhly takto skladať nedajú. Návrh:

- svet stojí, **hráč má polohu a vlastnú maticu natočenia**,
- každý obraz: poloha lode voči hráčovi = transponovaná matica hráča x (loď − hráč),
- natočenie lode na obrazovke = súčin matice hráča a matice lode (odhad asi 3 000
  cyklov na loď),
- maticu hráča treba občas narovnať, inak sa chybami skreslí.

Toto najprv vyskúšame v Python referencii, kým napíšeme prvú inštrukciu.

## Etapy

Každá etapa: najprv referencia v Pythone, potom 6502, test na pixel v py65, obraz
vo VICE a na konci skúška na skutočnom stroji.

| # | Obsah | Hotovo, keď |
|---|---|---|
| 0 | Dokončiť optimalizácie | testy prešli, zmerané na Ultimate |
| 1 | Rozloženie obrazovky: výhľad 68 riadkov, hires text a rám prístrojov, raster split | lode sa orezávajú vo výhľade, na stroji nič nebliká |
| 2 | Kamera hráča a joystick, lode mimo záberu sa nekreslia, vzdialené ako bodka | dá sa otočiť dookola a lode nájsť |
| 3 | Hviezdny prach | je vidno smer a rýchlosť letu |
| 4 | Radar, rýchlosť, energia | radar sedí s tým, čo vidno vpredu |
| 5 | Laser, zásahy, výbuch | loď sa dá zostreliť |
| 6 | Správanie nepriateľov, vlny, skóre, koniec hry, úvod | dá sa prehrať aj zahrať znova |
| 7 | Zvuky (SID) | laser, zásah, výbuch |
| 8 | Ladenie na stroji, NTSC | drží snímkovú frekvenciu |

## Stav (koniec 13. 12. 2026): etapa 1 rozpracovaná

Hotové: referencia obrazovky `ref/game.py` (výhľad, texty, prístroje, zameriavač),
rozloženie odsúhlasené. `ref/scene.py` vie kresliť do výrezu. 6502 časť ešte nie je.

Ďalšie kroky:

1. `game.asm`: `GAME = 1`, `VIEWER = 1` a `.include "ship.asm"`, aby sa demá
   nezmenili (porovnať `.prg` bajt po bajte). `run_test.build` musí aj preň volať
   `gen_ship`.
2. `poly16.asm`: konštanty `VTOP`/`VBOT` (demá 0/100, hra 8/76) v `clamp_row` a
   `edge16`; `SCR_CY` 42 pre hru.
3. `hud.asm` na `$9000` (pod `$4000` je len asi 1,4 KB): prístroje a popisky do
   oboch bufferov pri štarte, názov cieľa, FPS a zameriavač v každej snímke.
4. Raster split: prerušenie na linke 65 počká na 66 a zapne multicolor (`$D016` =
   `$18`), na linke 202 počká na 203 a zapne hires (`$08`), na 251 ostáva počítadlo
   snímok.
5. `gen_ship.py`: `hud.inc` (font, prístroje), objekty z `ref/game.py`, v záznamoch
   modelov pre hru čísla znakov namiesto posunov.
6. `run_game_test.py` (celá bitmapa a farby, orezanie hore a dole) a
   `vice/run_vice.py --game`.

## Rozpočet

**Pamäť:** voľných je asi 19 KB (zo zostavenia po optimalizáciách). Pod `$4000`
je však už len 1,4 KB, preto kód hry pôjde do bloku `$9000-$BFFF` (12 KB). `.prg`
tým narastie asi na 48 KB, alebo si pri štarte kód presunie na miesto.

**Čas (odhad):** nižší výhľad ušetrí časť výplne. Kamera, hviezdy, radar a logika ju
zase spotrebujú. Rátam so 6 loďami naraz pri 50 FPS, 8 je možných; overíme po
etape 2.

## Otvorené otázky

- Lode z Oolite sú len na nekomerčné použitie. Ak by mala byť hra voľnejšia,
  treba vlastné modely.
- Koľko druhov nepriateľov na začiatok? Navrhujem tri.
