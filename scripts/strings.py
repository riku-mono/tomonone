#!/usr/bin/env python3
"""Compares the strings the last Debug build used with the catalog. Fails on anything missing, unused or untranslated."""
import glob, json, sys
root = __file__.rsplit("/", 2)[0]
catalog = json.load(open(f"{root}/Tomonone/Resources/Localizable.xcstrings"))["strings"]
files = glob.glob(f"{root}/build/DerivedData.noindex/Build/Intermediates.noindex/Tomonone.build/Debug/Tomonone.build/Objects-normal/*/*.stringsdata")
if not files: sys.exit("build first: scripts/test.sh")
used = {e["key"] for f in files for name, t in json.load(open(f)).get("tables", {}).items() if name == "Localizable" for e in t}
bad = {"missing": used - set(catalog), "unused": set(catalog) - used,
       "no Japanese": {k for k, v in catalog.items() if v.get("localizations", {}).get("ja", {}).get("stringUnit", {}).get("state") != "translated"}}
for name, keys in bad.items():
    for k in sorted(keys): print(f"{name}: {k}")
print(f"{len(used)} strings used")
sys.exit(any(bad.values()))
