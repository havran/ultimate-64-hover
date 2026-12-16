"""Reference of mega/wide.asm: mega/ref_shires.py's picture on the whole 320 x 152."""
import importlib.util
import os

_spec = importlib.util.spec_from_file_location(
    "ref_shires_wide", os.path.join(os.path.dirname(os.path.abspath(__file__)), "ref_shires.py"))
_m = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(_m)
_m.W, _m.SCRW, _m.CX = 320, 320, 160
globals().update({k: v for k, v in vars(_m).items() if not k.startswith("__")})
