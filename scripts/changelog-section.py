#!/usr/bin/env python3
"""Prints one version's entry from CHANGELOG.md, as HTML (for Sparkle's update window) or Markdown (for the GitHub release).

    scripts/changelog-section.py 1.9.0 --html      # the update window: what the person sees before installing
    scripts/changelog-section.py 1.9.0 --markdown  # the release page
    scripts/changelog-section.py Unreleased --html # to preview what the next release will say

Exits with an error when the version has no entry, so a release never goes out with empty notes."""
import html, re, sys

version = sys.argv[1]
mode = "--markdown" if "--markdown" in sys.argv else "--html"
text = open(__file__.rsplit("/scripts/", 1)[0] + "/CHANGELOG.md", encoding="utf-8").read()
m = re.search(rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## \[|^\[[^\]]+\]: |\Z)", text, re.S | re.M)
if not m or not m.group(1).strip():
    sys.exit(f"CHANGELOG.md has no entry for {version}")
body = m.group(1).strip("\n")

if mode == "--markdown":
    print(body)
    sys.exit(0)

def inline(s):
    s = html.escape(s, quote=False)
    s = re.sub(r"\*\*(.+?)\*\*", r"<strong>\1</strong>", s)
    s = re.sub(r"`([^`]+)`", r"<code>\1</code>", s)
    s = re.sub(r"\[([^\]]+)\]\((https?://[^)\s]+)\)", r'<a href="\2">\1</a>', s)
    return s

out, in_list = [], False
for raw in body.split("\n"):
    line = raw.rstrip()
    if line.startswith("### "):
        if in_list: out.append("</ul>"); in_list = False
        out.append(f"<h3>{inline(line[4:])}</h3>")
    elif line.startswith("- "):
        if not in_list: out.append("<ul>"); in_list = True
        out.append(f"<li>{inline(line[2:])}")
    elif line.startswith("  ") and in_list and line.strip():
        out[-1] += " " + inline(line.strip())      # a bullet that carries on
    elif line.strip() and not in_list:
        out.append(f"<p>{inline(line.strip())}</p>")
    # blank lines end a bullet's text
    if not line.strip() and in_list and out and not out[-1].endswith("</li>") and out[-1].startswith("<li>"):
        out[-1] += "</li>"
    elif line.startswith("- ") and len(out) > 1 and out[-2].startswith("<li>") and not out[-2].endswith("</li>"):
        out[-2] += "</li>"
if in_list:
    if out[-1].startswith("<li>") and not out[-1].endswith("</li>"): out[-1] += "</li>"
    out.append("</ul>")
print('<style>body{font-family:-apple-system;font-size:13px}h3{margin:14px 0 4px;font-size:14px}ul{padding-left:18px}li{margin:0 0 8px}</style>')
print("\n".join(out))
