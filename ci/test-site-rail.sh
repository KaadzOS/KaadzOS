#!/bin/sh
# Static checks for the website waypoint scroll rail, shared by the landing
# page and the documentation page. Validates the rail markup, its anchors
# against real sections, the stylesheet fallbacks (hidden without JavaScript,
# shown at 961 px and wider, native scrollbar restored below that, hidden in
# print), the docs-only right clearance and the script wiring for both pages.
set -eu

root=$(cd "$(dirname "$0")/.." && pwd)

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required for the waypoint rail check" >&2
  exit 1
fi

if command -v node >/dev/null 2>&1; then
  node --check "$root/site/src/motion.js" || {
    echo "site/src/motion.js does not parse" >&2
    exit 1
  }
  node --check "$root/site/docs/docs.js" || {
    echo "site/docs/docs.js does not parse" >&2
    exit 1
  }
fi

python3 - "$root" <<'PY'
import sys
from html.parser import HTMLParser
from pathlib import Path

root = Path(sys.argv[1])
failures = []


def fail(message):
    failures.append(message)


class RailParser(HTMLParser):
    def __init__(self):
        super().__init__()
        self.level = 0
        self.section_ids = set()
        self.navs = []
        self.nav = None
        self.nav_level = 0
        self.mark = None
        self.mark_level = 0
        self.part = None
        self.part_level = 0

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        classes = set((attrs.get("class") or "").split())
        self.level += 1
        if tag == "section" and attrs.get("id"):
            self.section_ids.add(attrs["id"])
        if self.nav is None:
            if tag == "nav" and "scroll-rail" in classes:
                self.nav = {
                    "attrs": attrs,
                    "route": False,
                    "trail": False,
                    "dot": False,
                    "readout": False,
                    "marks": [],
                }
                self.nav_level = self.level
            return
        if "rail__route" in classes:
            self.nav["route"] = True
        if "rail__trail" in classes:
            self.nav["trail"] = True
        if "rail__dot" in classes:
            self.nav["dot"] = True
        if "rail__readout" in classes:
            self.nav["readout"] = True
        if self.mark is None and "rail__mark" in classes:
            self.mark = {
                "href": attrs.get("href", ""),
                "section": attrs.get("data-rail-section", ""),
                "aria": attrs.get("aria-label", ""),
                "parts": set(),
                "text": {},
            }
            self.nav["marks"].append(self.mark)
            self.mark_level = self.level
            return
        if self.mark is not None:
            for part in ("rail__name", "rail__index", "rail__tick"):
                if part in classes:
                    self.mark["parts"].add(part)
                    self.part = part
                    self.part_level = self.level
                    self.mark["text"][part] = ""

    def handle_data(self, data):
        if self.mark is not None and self.part is not None:
            self.mark["text"][self.part] += data

    def handle_endtag(self, tag):
        if self.nav is not None:
            if self.part is not None and self.level == self.part_level:
                self.part = None
            if self.mark is not None and self.level == self.mark_level:
                self.mark = None
                self.part = None
            elif self.mark is None and self.level == self.nav_level:
                self.navs.append(self.nav)
                self.nav = None
        self.level -= 1


pages = [
    {
        "name": "landing page",
        "html": root / "site/index.html",
        "js": root / "site/src/motion.js",
        "targets": ["image", "desktop", "packs", "proof", "download"],
        "labels": ["The image", "The desktop", "The packs", "The proof", "Download"],
    },
    {
        "name": "docs page",
        "html": root / "site/docs/index.html",
        "js": root / "site/docs/docs.js",
        "targets": ["overview", "desktop", "bluetooth", "apt", "build"],
        "labels": ["Start", "Use", "Daily driver", "Reference", "Build"],
    },
]

for page in pages:
    name = page["name"]
    html_text = page["html"].read_text(encoding="utf-8")
    parser = RailParser()
    parser.feed(html_text)
    parser.close()

    if len(parser.navs) != 1:
        fail(f"{name}: expected one scroll-rail nav, found {len(parser.navs)}")
        continue
    nav = parser.navs[0]
    if nav["attrs"].get("id") != "scroll-rail":
        fail(f"{name}: rail nav id must be scroll-rail")
    if not nav["attrs"].get("aria-label"):
        fail(f"{name}: rail nav needs an aria-label")
    for part in ("route", "trail", "dot", "readout"):
        if not nav[part]:
            fail(f"{name}: rail is missing its {part}")

    marks = nav["marks"]
    sections = [mark["section"] for mark in marks]
    if sections != page["targets"]:
        fail(f"{name}: rail marks {sections} do not match {page['targets']}")
    for index, (mark, label) in enumerate(zip(marks, page["labels"]), start=1):
        number = f"{index:02d}"
        target = mark["section"]
        if mark["href"] != "#" + target:
            fail(f"{name}: mark {number} href {mark['href']!r} does not match #{target}")
        if target not in parser.section_ids:
            fail(f"{name}: mark {number} targets missing section #{target}")
        if not {"rail__name", "rail__index", "rail__tick"} <= mark["parts"]:
            fail(f"{name}: mark {number} is missing name/index/tick parts")
        if mark["text"].get("rail__index", "").strip() != number:
            fail(f"{name}: mark {number} has index {mark['text'].get('rail__index', '')!r}")
        if mark["text"].get("rail__name", "").strip() != label:
            fail(f"{name}: mark {number} name is {mark['text'].get('rail__name', '')!r}, expected {label!r}")
        if mark["aria"] != f"{number} / {label}":
            fail(f"{name}: mark {number} aria-label is {mark['aria']!r}")

    if "/style.css" not in html_text:
        fail(f"{name}: does not load /style.css")
    if name == "docs page" and "/docs/docs.css" not in html_text:
        fail(f"{name}: does not load /docs/docs.css")
    if name == "docs page" and "/docs/docs.js" not in html_text:
        fail(f"{name}: does not load /docs/docs.js")

    js_text = page["js"].read_text(encoding="utf-8")
    for needle in ("setupScrollRail", "getElementById('scroll-rail')",
                   "classList.add('has-rail')", "dataset.railSection"):
        if needle not in js_text:
            fail(f"{name}: {page['js'].relative_to(root)} is missing {needle!r}")
    if "setupScrollRail();" not in js_text:
        fail(f"{name}: {page['js'].relative_to(root)} does not call setupScrollRail()")

style = (root / "site/style.css").read_text(encoding="utf-8")
rail_rules = [
    ".scroll-rail {",
    "display: none;",
    "position: fixed;",
    "html.has-rail { scrollbar-width: none; }",
    "html.has-rail::-webkit-scrollbar",
    "html.has-rail .scroll-rail { display: block; }",
    "@media (min-width: 961px)",
]
for needle in rail_rules:
    if needle not in style:
        fail(f"style.css: missing rail rule {needle!r}")
print_at = style.rfind("@media print")
if print_at == -1 or ".scroll-rail { display: none !important; }" not in style[print_at:]:
    fail("style.css: print styles must hide .scroll-rail")

docs_css = (root / "site/docs/docs.css").read_text(encoding="utf-8")
if "html.has-rail .docs-layout" not in docs_css or "padding-right: calc(var(--pad) + 68px);" not in docs_css:
    fail("docs.css: needs right clearance for the rail under html.has-rail at 961 px and wider")

if failures:
    for message in failures:
        print(f"FAIL: {message}", file=sys.stderr)
    sys.exit(1)

print("site waypoint rail check passed for the landing page and the docs page")
PY
