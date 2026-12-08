#!/usr/bin/env python3
"""Check that every link inside the generated website leads to a page and, with #, to a heading.

    python3 -I scripts/check-site-links.py SITE

SITE is the directory scripts/build-site.sh wrote. Every href and src in every page that is not a
web address is resolved against the page, and must name a file, or a directory that holds
index.html. A link with #anchor must also find an element with that id (or name) in the target.
Links to other sites are not followed, with one exception: an image whose address is a file page
on GitHub (github.com/.../blob/...) is broken, because that page is HTML and no browser can show it
as an image. Exit status 1 lists each broken link with its page.

KNOWN lists broken links the generator makes from workspace.dsl itself, each with why and how to
fix it. A known link that is no longer broken is reported, so the list cannot go stale unseen.
"""

import sys
from html.parser import HTMLParser
from pathlib import Path
from urllib.parse import unquote, urlsplit


# (page, link): reason. Empty today. An entry is for a broken link the generator makes from
# workspace.dsl itself, such as a diagram that links a container with components but no component
# view to a component page the generator never writes.
KNOWN: dict = {}


class Page(HTMLParser):
    def __init__(self) -> None:
        super().__init__(convert_charrefs=True)
        self.links: list[str] = []
        self.images: list[str] = []
        self.ids: set[str] = set()

    def handle_starttag(self, tag, attrs):
        for name, value in attrs:
            if value is None:
                continue
            if name in ("href", "src"):
                self.links.append(value)
                if tag == "img" and name == "src":
                    self.images.append(value)
            elif name == "id" or (tag == "a" and name == "name"):
                self.ids.add(value)


def parse(path: Path, cache: dict) -> Page:
    if path not in cache:
        page = Page()
        page.feed(path.read_text(encoding="utf-8", errors="replace"))
        cache[path] = page
    return cache[path]


def target_file(site: Path, page: Path, path: str) -> Path | None:
    """The file a relative link names, or None if it names nothing inside the site."""
    target = (page.parent / unquote(path)).resolve() if path else page
    if site not in target.parents and target != site:
        return None
    if target.is_dir():
        target = target / "index.html"
    return target if target.is_file() else None


def main() -> int:
    if len(sys.argv) != 2:
        print("usage: check-site-links.py SITE", file=sys.stderr)
        return 2
    site = Path(sys.argv[1]).resolve()
    if not (site / "index.html").is_file():
        print(f"{site} holds no site (no index.html)", file=sys.stderr)
        return 2
    cache: dict = {}
    broken = []
    checked = 0
    for page_path in sorted(site.rglob("*.html")):
        page = parse(page_path, cache)
        for image in page.images:
            parts = urlsplit(image)
            if parts.netloc == "github.com" and "/blob/" in parts.path:
                broken.append((str(page_path.relative_to(site)), image, "an image that is a GitHub page, not an image file"))
        for link in page.links:
            parts = urlsplit(link)
            if parts.scheme or parts.netloc or link.startswith(("data:", "mailto:")):
                continue
            checked += 1
            target = target_file(site, page_path, parts.path)
            where = str(page_path.relative_to(site))
            if target is None:
                broken.append((where, link, "no such page"))
            elif parts.fragment and target.suffix == ".html":
                if unquote(parts.fragment) not in parse(target, cache).ids:
                    broken.append((where, link, f"no #{parts.fragment} on that page"))
    known_seen = set()
    real = []
    for where, link, why in broken:
        if (where, link) in KNOWN:
            known_seen.add((where, link))
        else:
            real.append(f"{where}: {link} ({why})")
    stale = [f"{w}: {l} is in KNOWN but no longer broken; remove it" for w, l in KNOWN if (w, l) not in known_seen]
    for line in real + stale:
        print(line)
    for (where, link), reason in KNOWN.items():
        if (where, link) in known_seen:
            print(f"known: {where}: {link} ({reason})")
    print(f"{checked} links inside the site checked, {len(real)} broken, {len(known_seen)} known")
    return 1 if real or stale else 0


if __name__ == "__main__":
    sys.exit(main())
