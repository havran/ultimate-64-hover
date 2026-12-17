"""Write art/hud.web64proj, an X64 IDE project with the game's text characters, to draw them there.

The project holds the character set (spec: mega/mission.py), a 40 x 25 map with the bar and the fuel
gauge as the game shows them and every character once more below, and a small program that puts the
map on the screen. An existing file is kept (it may hold drawings) unless --force is given.
"""
import base64
import json
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path[:0] = [HERE, os.path.join(HERE, "..", "ref"), os.path.join(HERE, "..")]
import mission as GM  # noqa: E402

OUT = os.path.join(HERE, "..", "art", "hud.web64proj")


def characters():
    """[(bytes, name)] without repeats, the blank first: the project's character codes."""
    named = [(GM.BLANK, "blank")]
    for d in range(len(GM.GLYPHS)):
        named.append((GM.digit_char(d), "digit %s" % (str(d) if d < 10 else ("left", "right", "up", "down")[d - 10])))
    named += [(c, "ship " + half) for c, half in zip(GM.ship_chars(), ("left", "right"))]
    named += [(GM.square_char(n), "square %d" % n) for n in range(1, 10)]
    named += [(GM.letter_char(i), "letter " + "FUEL"[i]) for i in range(len(GM.LETTERS))]
    named += [(GM.bar_char(k), "gauge %d of 4" % k) for k in range(1, 5)]
    out = {}
    for char, name in named:
        out.setdefault(char, []).append(name)
    return [(char, ", ".join(names)) for char, names in out.items()]


def screen(chars):
    """(codes, colour RAM) of the 1000 cells."""
    code = {char: i for i, (char, _) in enumerate(chars)}
    codes, colours = [0] * 1000, [GM.WHITE] * 1000

    def put(at, char, colour):
        codes[at], colours[at] = code[char], colour

    # the bar on row 0 and the gauge on row 19, as they lie in the game
    cells = GM.hud_cells(visited=1 | 8, target=1, lives=3, score=1234, vx=900, vz=0, vy=-80, fuel=21000)
    for i, (char, colour) in enumerate(cells):
        if i < 40 or i >= 80:
            put(i if i < 40 else 19 * 40 + i - 80, char, colour)
    # every character once more, to draw on
    for d in range(len(GM.GLYPHS)):
        put(4 * 40 + 1 + 2 * d, GM.digit_char(d), GM.WHITE)
    for n in range(9):
        put(7 * 40 + 1 + 2 * n, GM.square_char(n + 1), GM.GREEN)
        put(9 * 40 + 1 + 2 * n, GM.square_char(n + 1), GM.RED)
    for k, (char, colour) in enumerate(zip(GM.ship_chars(), (GM.WHITE, GM.SHADE))):
        put(11 * 40 + 1 + k, char, colour)
    for i in range(len(GM.LETTERS)):
        put(11 * 40 + 5 + i, GM.letter_char(i), GM.WHITE)
    for k in range(4):
        put(13 * 40 + 1 + 2 * k, GM.bar_char(k + 1), GM.GREEN)
    return codes, colours


def b64(values):
    return base64.b64encode(bytes(values)).decode()


SOURCE = """; The game's text characters on the screen, as the game shows them (run it to look).
SCREEN = $0400
COLOR = $d800
CHARSET = $3000

start:
    sei
    lda #$00
    sta $d020
    sta $d021
    ldx #$00
copy:
%s    inx
    bne copy
    lda #$1c
    sta $d018
    lda #$c8
    sta $d016
forever:
    jmp forever

* = $4800                   ; where the editor wants a character set: a 2 KB boundary
.incbin chars, "assets/chars/hud.chr"
.incbin cells, "assets/maps/hud.map"
.incbin colours, "assets/maps/hud.color.bin"
"""


def project():
    chars = characters()
    assert len(chars) <= 256
    codes, colours = screen(chars)
    data = [b for char, _ in chars for b in GM.drawn(char)]
    names = [name for _, name in chars] + [""] * (256 - len(chars))
    used = dict(zip(codes, colours))
    copy = ["    lda chars+$%03x,x\n    sta CHARSET+$%03x,x\n" % (256 * p, 256 * p) for p in range(8)]
    copy += ["    lda cells+$%03x,x\n    sta SCREEN+$%03x,x\n    lda colours+$%03x,x\n    sta COLOR+$%03x,x\n"
             % ((at,) * 4) for at in (0, 0x100, 0x200, 0x2E8)]
    charset_id, map_id = "w64-c64a0001", "w64-c64a0002"
    palette = {"background": 0, "multicolor1": GM.SHADE, "multicolor2": GM.DGREY, "foreground": GM.WHITE,
               "mode": "mono"}
    common = {"dirty": False, "lastCompiledHash": None, "lastPatchedHash": None}
    charset = dict(common, path="assets/chars/hud.chr", name="hud.chr", kind="charset", mode="mono",
                   width=8, height=8, count=256, colors=palette, includePath="assets/chars/hud.inc",
                   assetId=charset_id, encoding="base64", bytes=b64(data + [0] * (2048 - len(data))),
                   asset={"schema": "web64.ide.graphicsAsset", "version": 3, "kind": "charset",
                          "assetId": charset_id, "mode": "mono", "displayMode": "text-hires",
                          "coloringMethod": "per-cell",
                          "displayProfile": {"version": 1, "mode": "text-hires",
                                             "coloringMethod": "per-cell", "background0": 0,
                                             "background1": GM.SHADE, "background2": GM.DGREY, "background3": 5,
                                             "foreground": GM.WHITE, "paletteProfile": None},
                          "width": 8, "height": 8, "count": 256, "colors": palette,
                          "characterColors": [used.get(i, GM.WHITE) for i in range(256)],
                          "screenColors": [0] * 256, "materials": [0] * 256, "characterNames": names,
                          "characterTags": [[] for _ in range(256)], "frames": [], "animations": [],
                          "tiles": [], "paletteProfile": None, "nextFrameSerial": 0,
                          "includePath": "assets/chars/hud.inc"})
    planes = {name: {"kind": name, "bytesPerCell": 1, "encoding": "base64", "bytes": b64(values)}
              for name, values in (("color-ram", colours), ("material", [0] * 1000))}
    shape = {"charsetPath": "assets/chars/hud.chr", "mapWidth": 40, "mapHeight": 25, "indexSize": 1,
             "cellKind": "character", "mapName": "HUD"}
    screen_map = dict(common, path="assets/maps/hud.map", name="hud.map", kind="map",
                      includePath="assets/maps/hud.inc", assetId=map_id, encoding="base64", bytes=b64(codes),
                      asset=dict(shape, schema="web64.ide.tileAsset", version=2, assetId=map_id, kind="map",
                                 includePath="assets/maps/hud.inc", charsetAssetId=charset_id, planes=planes,
                                 flexGrid=None, keyMap=None), **shape)
    binaries = [{"path": "assets/maps/hud.%s.bin" % short, "name": "hud.%s.bin" % short, "kind": "binary",
                 "generated": True, "generatedFrom": "assets/maps/hud.map", "dirty": False, "mapPlane": plane,
                 "encoding": "base64", "bytes": planes[plane]["bytes"]}
                for short, plane in (("color", "color-ram"), ("material", "material"))]
    emulator = {"emulatorScale": "fit", "livePatchEnabled": True, "audioEnabled": False, "audioMuted": False,
                "audioVolume": 1, "sidQuality": "fastsid", "scanlinesEnabled": False, "warpEnabled": False,
                "speedMultiplier": 1, "drive9Enabled": True, "driveSoundEnabled": False, "gamepadEnabled": False,
                "joystickPort": 2}
    return {
        "kind": "web64.ide.project", "version": 4, "savedAt": "2026-12-17T00:00:00.000Z",
        "main": {"fileName": "main.asm", "origin": "$4000",
                 "source": SOURCE % "".join(copy)},
        "c": {"enabled": False},
        "build": {"version": 1, "activeTargetId": "main", "compatibilityDefaults": [], "targets": [{
            "id": "main", "label": "Main", "kind": "prg", "rootPath": "main.asm", "inputs": ["main.asm"],
            "entrySymbol": "start", "origin": "$4000", "outputName": "hud.prg", "artifactContribution": "",
            "defines": {}, "compatibilityModules": [], "assemblyDialect": "web64-native", "c": {"enabled": False},
            "cartridge": {}, "test": {}}]},
        "emulator": emulator,
        "settings": {"version": 2, "live": {"compilationEnabled": False, "compileOnSave": False,
                                            "compileOnImport": False, "debounceProfile": "balanced",
                                            "staleResultPolicy": "mark-stale"}},
        "workspace": {"selectedFile": None, "editor": None, "emulatorCollapsed": False},
        "media": {"version": 2, "files": [], "disks": [], "diskSets": []},
        "files": [charset, screen_map] + binaries,
    }


def main():
    if os.path.exists(OUT) and "--force" not in sys.argv:
        sys.exit("%s exists and may hold drawings; --force writes over it" % os.path.normpath(OUT))
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(project(), f, indent=1)
    print("%s: %d characters" % (os.path.normpath(OUT), len(characters())))


if __name__ == "__main__":
    main()
