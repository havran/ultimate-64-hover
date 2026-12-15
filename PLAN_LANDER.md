# Plán hry nad krajinou (návrh, 14. 12. 2026)

Pracovný názov **Lander**. Vlastný dizajn v žánri „loď letí nízko nad krajinou“:
vlastné modely, farby, mapa aj pravidlá, z klasických hier tohto žánru berieme len
všeobecnú techniku. Cieľ: 50 FPS na Ultimate 64 (64 MHz, PAL), na obyčajnom C64
pôjde len pomaly.

## Stav (14. 12. 2026)

Hotové a overené (py65 pixel po pixeli, Ultimate 64-II):

- krajina 12 x 12 dlaždíc, kamera s pevnou orientáciou (pohľad „d“, ~25° pod
  horizont), jedna dlaždica = jeden štvoruholník, nemonotónne ako dva trojuholníky,
- farby V2 (trieda dlaždice v screen RAM: zem, more, plocha),
- hmla v zadných 2 radoch, spodných 5 riadkov znakov sa nekreslí (miesto pre panel),
- mapa 64 x 64 sa opakuje dookola (torus), bez okrajov,
- Ultimate: 50 FPS pri 64 aj 48 MHz; bez synchronizácie 97 až 112 FPS pri 64 MHz
  (`$8F`) a 67 až 78 FPS pri 48 MHz s badlines (`$0E`). Na loď a objekty teda pri
  48 MHz zostáva asi štvrtina snímky, pri 64 MHz asi polovica.

Programy: `lander_v2_d_cut5.prg` (pevná dráha), `lander_joy.prg` (joystick).
Podrobnosti a čísla v `README.md` (Lander krok 1 až 3).

Etapa 1 je hotová (py65, VICE, Ultimate cez API); skutočný joystick ešte treba skúsiť:
hore/dole dopredu a dozadu, vľavo/vpravo do strán, fire + hore/dole výška.
Najhoršia snímka je pri nízkej výške (765 k cyklov, odhadom 81 % pri 48 MHz a 61 %
pri 64 MHz), teda pri 48 MHz na loď ostáva už len asi pätina snímky.

Etapa 2 je hotová (py65, VICE, Ultimate cez API): vlastná loď („chrobák“) kreslená
za behu do 4 multicolor sprajtov (2 x 2), tieň v bitmape, kamera sleduje loď, loď sa
natáča do smeru letu a nakláňa. Program `lander_craft.prg`. Sprajty nechávajú krajine
všetky farby; štyri sprajty ostávajú voľné na strely a nepriateľov (a multiplexer).

Etapa 3 je hotová (py65, VICE, Ultimate cez API): ťah na fire, gravitácia, odpor,
strop, pristátie len na ploche (pomaly a takmer rovno), inak náraz a reštart na ploche.
Program `lander_fly.prg`. Kamera pod výšku 140 neklesá, pri zemi klesá loď po
obrazovke k tieňu. Konštanty letu sú v `ref/lander_fly.py`.

Etapa 4 je hotová (py65, VICE, Ultimate cez API): panel v odrezaných riadkoch priamo
v bitmape (palivo ako pruh, výška nad zemou, vodorovná a zvislá rýchlosť, skóre), palivo
sa spaľuje ťahom a dopĺňa na ploche, skóre dáva pristátie po lete aspoň 30 jednotiek
vysoko. Rastrový delič netreba. Spec v `ref/lander_panel.py`, kód v `panel.asm`.
Neskôr: hover spaľuje 20 jednotiek za snímku z 20480 (asi 20 s), bočný ťah štvrtinu,
a za loďou lietajú výfukové bodky (sprajty 4 až 7, `ref/lander_plume.py`, `plume.asm`).

Etapa 5 je hotová v py65 a VICE: kváder, ihlan, veža, strom a vysoká veža (dvojnásobná, na
nízkom teréne) na plochých dlaždiciach, 179 objektov na mape, kreslené hneď po svojej dlaždici (`ref/lander_objects.py`,
`objects.asm`). Objekty sa kreslia dvoma globálnymi farbami (čierna a svetlozelená, 5 tónov),
takže nemenia farby buniek a na okrajoch nevznikajú kolízie s krajinou. Cena na 1 MHz:
kváder okolo 16 000, ihlan 15 000, veža 20 000, strom 11 000 cyklov; najhoršia snímka
864 822 cyklov. Náraz do objektu je zrážka (podlaha nad pôdorysom objektu je jeho vrch, nikdy
pristátie). Loď sa skrýva za bližšími objektmi (softvérová maska: sprajtové pixely sa vymažú
všade, kde sa po tieni lode nakreslilo niečo bližšie; `cover` v `craft.asm`), stojí to asi 0,6 %
snímky (Ultimate, meraný); maskuje sa aj výfuk. Sprite multiplexer (`mux.asm`, `ref/lander_mux.py`)
dáva strelám a nepriateľom sprajty, ktoré sú práve voľné (loď a výfuk majú pevné, spolu 6 sprajtov
reťazených po dva obrazy, takže 2 sprajty sú vždy voľné); stojí asi 0,6 % snímky (Ultimate, meraný),
VICE ho overil na 15 sprajtoch. Strely (`ref/lander_shots.py`, `shots.asm`): RETURN alebo fire
joysticku v porte 1, 4 strely, zánik časom alebo zemou; kopce a objekty bližšie než strela ju
zakrývajú (každá strela má vlastný blok sprajtu, ktorý sa po vykreslení krajiny orezáva); py65 aj VICE
sedí. Zostáva: lacnejšie kreslenie, nepriatelia.

## Kľúčové rozhodnutie: kamera sa neotáča

Kamera ostáva s pevnou orientáciou a iba sleduje loď (posun x, z, prípadne výška).
Otáča sa len loď. Tým zostane projekcia krajiny lacná (1/z raz na rad). Otáčanie
celej krajiny by znamenalo 1/z pre každý roh a iné poradie kreslenia; zatiaľ nie.

## Etapy

Každá etapa: najprv referencia v Pythone, potom 6502, test na pixel v py65, VICE
a nakoniec skúška na stroji.

| # | Obsah | Hotovo, keď |
|---|---|---|
| 1 | Kamera sleduje bod namiesto pevnej dráhy; plynulý pohyb vo všetkých smeroch (aj dozadu a do strán), výška kamery | dá sa „preletieť“ mapou joystickom bez lode |
| 2 | Loď: vlastný model, otáčanie (smer a náklon), kreslenie do krajiny na správnom mieste v poradí radov, tieň na zemi | loď je vidno, nekazí poradie s krajinou |
| 3 | Fyzika: ťah, gravitácia, zotrvačnosť; výška zeme pod loďou, pristátie na ploche, náraz | dá sa vzlietnuť, preletieť a pristáť |
| 4 | Panel v odrezanom spodku: palivo, výška, rýchlosť, skóre (hires alebo farby buniek) | čísla sedia s letom |
| 5 | Objekty na zemi (kváder, ihlan, veža, strom) kreslené s radom, v ktorom stoja | nepreblikávajú cez kopce (hotové, py65 a VICE) |
| 6 | Strely, častice, nepriatelia, ciele misie | dá sa hrať |
| 7 | Zvuky (SID) | motor, výstrel, výbuch |
| 8 | Väčší svet: mapa v REU alebo výšky počítané za behu; NTSC; ladenie na stroji | svet sa neopakuje každých 64 dlaždíc |

## Rýchlosť (čo ešte vieme získať)

Podľa profilu ide čas hlavne na réžiu polygónu (hrany, delenie, príprava riadkov),
nie na zápis bajtov. Ďalšie kroky, ak bude treba miesto pre loď a objekty:

1. Každú spoločnú hranu susedných dlaždíc počítať raz (dnes sa delí a prechádza dvakrát).
2. Lacnejšia príprava krátkych riadkov (1 až 2 bajty).
3. Mazať len to, čo nová snímka neprekryje (dnes ~6 % času).

## Záverečné odporúčanie: 25 snímok/s (PAL) a 30 snímok/s (NTSC)

Ak by na konci chýbal čas (hlavne pri 48 MHz alebo s viac objektmi), najlacnejšie
zrýchlenie je vykresľovať len každý druhý vblank. Nie je to hotové, ide o odporúčanie:

- **Prečo nie 24:** 24 nedelí 50 ani 60, každá niekoľkátá snímka by sa zdvojila a trhala.
  Každý druhý vblank dá 25 (PAL a SECAM, 50 Hz) a 30 (NTSC, 60 Hz), obe plynulé.
- **Čas:** rozpočet snímky sa zdvojnásobí. Najhoršia snímka je 790 011 cyklov (py65, 1 MHz,
  bez badlines), čo je odhadom 42 % snímky pri 25 Hz na 48 MHz (dnes 84 % pri 50 Hz).
- **Fyzika v reálnom čase:** gravitácia, ťah, odpor, spotreba paliva a častice výfuku sú
  dnes na snímku. Pri 25 Hz by sa všetko spomalilo na polovicu a v NTSC by sa to líšilo od
  PAL, preto treba konštanty prepočítať na krok času (1/25 s a 1/30 s): referencia
  (`ref/lander_fly.py`, `ref/lander_plume.py`) a testy parametrické podľa normy.
- **Kde:** `wait_flip` počká na dva vblank namiesto jedného (`vbl` už počíta IRQ na riadku
  251), úvodná obrazovka už pozná normu (`b_pal`).
- **Neoverené:** ako to vyzerá a ovláda sa pri 25 Hz na stroji.

## Otvorené otázky

- Ovládanie: joystick (otáčanie + ťah), alebo myš ako v niektorých hrách žánru?
- Panel: hires text cez raster split (ako v pláne „Hliadka“), alebo len farby buniek?
- Overiť na stroji, či hmla a odrezanie stačia proti doskakovaniu na bokoch; ak nie,
  pridať stĺpce vzadu alebo rámik.
