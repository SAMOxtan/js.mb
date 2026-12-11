#!/usr/bin/env python3
"""R6 gate: the async $DONE runner shim in full_gap.py and the host-layer
regression guard must stay byte-identical. A drift would make the wbtest
green while CI observes a different contract."""
import re, sys, os
HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
sys.path.insert(0, HERE)
import full_gap as fg
shim = fg.ASYNC_DONE_SHIM.strip()
assert "$DONE" in shim and "__T262_DONE_PASS__" in shim, "shim lost $DONE"
wb = open(os.path.join(ROOT, "src/host/host_wbtest.mbt"), encoding="utf-8").read()
m = re.search(r"let async_done_shim : String =(.*?)\n\n///\|", wb, re.S)
assert m, "host_wbtest.mbt lost async_done_shim"
# Reconstruct the MoonBit string-literal concatenation.
parts = re.findall(r'"((?:[^"\\]|\\.)*)"', m.group(1))
import json
rebuilt = "".join(json.loads('"' + x + '"') for x in parts).strip()
assert rebuilt == shim, ("async shim drift:\n--- full_gap ---\n%s\n--- wbtest ---\n%s" % (shim, rebuilt))
print("  async $DONE shim: full_gap.py == host_wbtest.mbt OK")
