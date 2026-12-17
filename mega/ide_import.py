"""Take the characters redrawn in art/hud.web64proj (X64 IDE, saved there) into the game.

Only the shapes of the characters mega/gen_ide.py put into the project are taken, not colours or the
map. They go to mega/chars_edit.json, which mega/mission.py reads; then build the game as usual.
--dry only says what has changed.
"""
import base64
import json
import os
import sys

import gen_ide as I

GM = I.GM


def main():
    with open(I.OUT, encoding="utf-8") as f:
        files = json.load(f)["files"]
    data = base64.b64decode(next(r for r in files if r.get("kind") == "charset")["bytes"])
    chars = I.characters()
    assert len(data) >= 8 * len(chars), "the set in the project is shorter than the game's"
    edits, changed = [], []
    for code, (char, name) in enumerate(chars):
        drawn = tuple(data[8 * code:8 * code + 8])
        if drawn == char:
            continue
        assert char != GM.BLANK, "character 0 is the blank and has to stay empty"
        edits.append([list(char), list(drawn)])
        changed.append("%d (%s)" % (code, name))
    extra = sum(any(data[at:at + 8]) for at in range(8 * len(chars), len(data), 8))
    print("%d characters redrawn%s" % (len(changed), ": " + "; ".join(changed) if changed else ""))
    if extra:
        print("%d more characters are drawn past the game's %d: nothing shows them" % (extra, len(chars)))
    if "--dry" in sys.argv:
        return
    if edits:
        with open(GM.EDITS, "w", encoding="utf-8", newline="\n") as f:
            json.dump(edits, f)
    elif os.path.exists(GM.EDITS):
        os.remove(GM.EDITS)


if __name__ == "__main__":
    main()
