#!/usr/bin/env python3
"""Reads `android analyze --format=json` (on stdin) for Ferb Link's smoke build's app bundle: prints its DEX
size and R8's metrics, and fails on a keep-rule finding or warning not in the baseline.

  analyze.py BASELINE [--update] < analyze.json

android CLI 1.1 reports no keep-rule findings for Ferb's or Ferb Link's bundle (a copy of Ferb's scripts/analyze.py) (its optimization pack has fields
for them: warnings, blocked or package-wide keep rules), so the baseline is empty and the check
fails as soon as one appears. --update writes the current findings as the baseline.
"""
import json, re, sys

def findings(node, path=""):
    """Every non-empty value under a key that names a warning or a keep rule, as "path: value"."""
    out = []
    if isinstance(node, dict):
        for key, value in node.items():
            here = f"{path}.{key}" if path else key
            if re.search(r"warning|keeprule|blocked", key, re.I) and value not in (None, "", [], {}):
                out.append(f"{here}: {json.dumps(value, sort_keys=True)}")
            else:
                out += findings(value, here)
    elif isinstance(node, list):
        for i, item in enumerate(node):
            out += findings(item, f"{path}[{i}]")
    return out

def main():
    baseline_path, update = sys.argv[1], "--update" in sys.argv[2:]
    text = sys.stdin.read()
    # The CLI prints progress ("Downloading optimization pack...") before the JSON.
    data = json.loads(text[text.index("{"):])
    result = data["results"][0]
    opt = result.get("optimization", {})
    bundle = opt.get("bundleAnalysisResult") or opt.get("apkAnalysisResult") or {}
    r8 = bundle.get("r8Json", {})
    stats = r8.get("stats", {})
    dex = int(bundle.get("uncompressedDexSizeBytes", 0))
    print(f"DEX: {dex} bytes ({dex / 2**20:.2f} MiB), uncompressed")
    if r8:
        print(f"R8 {r8.get('version')}: shrinking {stats.get('shrinkingRatio', 0):.1%}, optimization {stats.get('optimizationRatio', 0):.1%}, "
              f"obfuscation {stats.get('obfuscationRatio', 0):.1%}; options {json.dumps(r8.get('options', {}), sort_keys=True)}; "
              f"resources {r8.get('resourceOptimizationStatus', '?')}")
    marker = bundle.get("r8DexMarkerMetadata", {})
    print(f"R8 enabled {marker.get('r8Enabled')}, full mode {marker.get('fullModeEnabled')}")
    found = sorted(set(findings(data)))
    if update:
        json.dump(found, open(baseline_path, "w"), indent=1)
        open(baseline_path, "a").write("\n")
        print(f"Baseline written: {len(found)} findings")
        return 0
    known = set(json.load(open(baseline_path)))
    new = [f for f in found if f not in known]
    print(f"Keep-rule findings and warnings: {len(found)} ({len(new)} not in the baseline)")
    for f in new:
        print(f"  new: {f}")
    return 1 if new else 0

if __name__ == "__main__":
    sys.exit(main())
