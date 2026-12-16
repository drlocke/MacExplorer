#!/usr/bin/env python3
"""Three-way merge of String Catalogs: base, ours (repository), theirs (workspace) → output.

Keys added or changed in either side are kept; a key changed on both sides takes the workspace
version. Keys deleted on one side and unchanged on the other are deleted.
"""
import json
import sys

base_path, ours_path, theirs_path, out_path = sys.argv[1:5]


def load(path):
    try:
        with open(path, encoding="utf-8") as handle:
            return json.load(handle)
    except FileNotFoundError:
        return {"sourceLanguage": "en", "strings": {}, "version": "1.0"}


base, ours, theirs = load(base_path), load(ours_path), load(theirs_path)
b, o, t = base.get("strings", {}), ours.get("strings", {}), theirs.get("strings", {})
merged = {}
for key in set(b) | set(o) | set(t):
    in_b, in_o, in_t = key in b, key in o, key in t
    if in_o and in_t:
        merged[key] = t[key] if t[key] != b.get(key) else o[key]
    elif in_t and not in_o:
        if not in_b or t[key] != b[key]:
            merged[key] = t[key]
    elif in_o and not in_t:
        if not in_b or o[key] != b[key]:
            merged[key] = o[key]
result = dict(ours)
result["strings"] = {key: merged[key] for key in sorted(merged)}
with open(out_path, "w", encoding="utf-8") as handle:
    json.dump(result, handle, ensure_ascii=False, indent=2, sort_keys=False)
    handle.write("\n")
