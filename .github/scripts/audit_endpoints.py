#!/usr/bin/env python3 -I
"""
Audit outbound network endpoints in Rust source.

Scans every .rs file (excluding test-only patterns) for http/https URLs and
fails if any URL falls outside the approved allowlist.  Run this before a
release to confirm no new outbound destination was introduced.

Exit 0 = clean.  Exit 1 = unknown endpoint(s) found.
"""

import re
import sys
import pathlib

ROOT = pathlib.Path(__file__).resolve().parent.parent

# URLs in these paths are test/example data, not real outbound calls.
TEST_PATH_FRAGMENTS = ("/tests/", "/examples/", "_test.rs", "test_")

URL_RE = re.compile(r"https?://[^\s\"'\\>,\)\]]+")

# Lines starting with these (after strip) are comments — still scanned,
# but doc-comment URLs for specs (ietf, w3.org) are common false positives.
SPEC_DOMAINS = (
    "www.webrtc.org/experiments/",
    "www.ietf.org/id/",
    "www.w3.org/",
)

# Approved domain suffixes / prefixes for real outbound connections.
ALLOWLIST = [
    # Microsoft infrastructure
    ".microsoft.com",
    ".microsoftonline.com",
    ".office.com",
    ".sharepoint.com",
    ".skype.com",
    ".live.com",
    ".azure.com",
    "aka.ms",
    "graph.microsoft.com",
    # Our own update-check / release-page (fork)
    "api.github.com/repos/jithintm/rusty-teams/",
    "github.com/jithintm/rusty-teams/",
]

# URLs that are placeholder / test values even outside test files
# (e.g. SDP namespace URIs used as string constants, not HTTP calls).
PLACEHOLDER_PATTERNS = [
    re.compile(p) for p in [
        r"https?://[^\s\"']*\.example(?:\.com)?[/\"]",
        r"https?://[^\s\"']*\.example/",
        r"https?://(?:conv|cc|x|h)/",          # single-segment test hostnames
        r"https?://trouter\.example/",
        r"https?://127\.0\.0\.1",
        r"https?://localhost",
    ]
]


def is_allowed(url: str) -> bool:
    # Spec namespace URIs (used in SDP, not real HTTP)
    for spec in SPEC_DOMAINS:
        if spec in url:
            return True
    # Allowlist
    for entry in ALLOWLIST:
        if entry in url:
            return True
    # Placeholder patterns
    for pat in PLACEHOLDER_PATTERNS:
        if pat.search(url):
            return True
    return False


def is_test_path(path: pathlib.Path) -> bool:
    s = path.as_posix()
    return any(frag in s for frag in TEST_PATH_FRAGMENTS)


def scan() -> list[tuple[pathlib.Path, int, str]]:
    hits: list[tuple[pathlib.Path, int, str]] = []
    for rs in sorted(ROOT.rglob("*.rs")):
        if is_test_path(rs):
            continue
        try:
            text = rs.read_text(encoding="utf-8", errors="replace")
        except OSError:
            continue
        for lineno, line in enumerate(text.splitlines(), 1):
            for url in URL_RE.findall(line):
                if not is_allowed(url):
                    hits.append((rs, lineno, url))
    return hits


def main() -> int:
    hits = scan()
    if not hits:
        print("endpoint-audit: OK — all URLs are in the allowlist.")
        return 0

    print(f"endpoint-audit: FAIL — {len(hits)} unknown URL(s):\n")
    for path, lineno, url in hits:
        rel = path.relative_to(ROOT)
        print(f"  {rel}:{lineno}  {url}")
    print(
        "\nIf this is a real outbound endpoint, add it to ALLOWLIST in "
        ".github/scripts/audit_endpoints.py and document why in the PR."
    )
    return 1


if __name__ == "__main__":
    sys.exit(main())
