"""The install page and what the app reads to find an update: page.py FOLDER ADDRESS VERSION BUILD. Called by release.sh."""
import json, plistlib, sys, zipfile
from html import escape
from pathlib import Path

folder, address, version, build = Path(sys.argv[1]), sys.argv[2].rstrip("/"), sys.argv[3], sys.argv[4]
ipa = f"Nod-{build}.ipa"
with zipfile.ZipFile(folder / ipa) as z:  # look at what was really signed
    info = plistlib.loads(z.read("Payload/Nod.app/Info.plist"))
if (info["CFBundleShortVersionString"], info["CFBundleVersion"]) != (version, build):
    sys.exit("Error: the signed app is not the one that was built.")
(folder / "manifest.plist").write_bytes(plistlib.dumps({"items": [{"assets": [{"kind": "software-package", "url": f"{address}/{ipa}"}], "metadata": {"bundle-identifier": info["CFBundleIdentifier"], "bundle-version": build, "kind": "software", "title": "Nod"}}]}))
(folder / "version.json").write_text(json.dumps({"version": version, "build": int(build)}))
(folder / "index.html").write_text(f"""<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light dark"><title>Nod for iPhone</title>
<style>:root{{--bg:#f2f3f1;--ink:#111412;--soft:#55605a;--go:#0f7a3f;--on:#fff}}@media(prefers-color-scheme:dark){{:root{{--bg:#111412;--ink:#f1f4f1;--soft:#a5b0a9;--go:#4fdc82;--on:#0a1a10}}}}
body{{margin:0;background:var(--bg);color:var(--ink);font:1.0625rem/1.5 system-ui;padding:48px 24px}}main{{max-width:440px;margin:auto}}h1{{font-size:2rem;line-height:1.1;margin:0 0 12px}}p{{color:var(--soft)}}
a{{display:block;text-align:center;background:var(--go);color:var(--on);font-weight:600;text-decoration:none;border-radius:20px;corner-shape:squircle;padding:16px;margin:28px 0}}a:active{{opacity:.8}}a:focus-visible{{outline:3px solid var(--ink);outline-offset:3px}}</style>
<main><h1>Nod for iPhone</h1><p>Version {escape(version)}</p><a href="itms-services://?action=download-manifest&amp;url={escape(address)}/manifest.plist">Install</a>
<p>Then look for Nod on your Home Screen. If it does not open, turn on Developer Mode in Settings &gt; Privacy &amp; Security.</p></main></html>""")
