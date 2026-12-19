#!/usr/bin/python3
"""Search Spotlight and prioritize exact names and useful local paths."""
import os
import re
import subprocess
import sys


def rank(path, term, home):
    name = os.path.basename(path.rstrip('/')).casefold()
    query = term.casefold()
    name_rank = 0 if name == query else 1 if name.startswith(query) else 2 if query in name else 3
    location = 0 if path == home or path.startswith(home + '/') else 1
    noisy = any(part in path for part in ('/Library/', '/node_modules/', '/.git/', '/System/', '/Developer/'))
    directory = not os.path.isdir(path)
    return (name_rank, location, noisy, directory, len(path), path.casefold())


def main():
    if len(sys.argv) not in (3, 4) or (len(sys.argv) == 4 and sys.argv[3] != "--all"):
        return 2
    root, query = sys.argv[1:3]
    all_results = len(sys.argv) == 4
    if len(query.strip()) < 2:
        return 0
    # Spotlight's -name treats punctuation as token separators: .md can
    # otherwise match mdutil and other unrelated names.  A suffix query uses
    # the filename metadata predicate and is checked again after lookup.
    suffix_match = re.fullmatch(r"\*?(\.[A-Za-z0-9_+-]+(?:\.[A-Za-z0-9_+-]+)*)", query.strip())
    suffix = suffix_match.group(1).casefold() if suffix_match else None
    lookup = ['kMDItemFSName == "*%s"cd' % suffix] if suffix else ['-name', query]
    try:
        result = subprocess.run(['/usr/bin/mdfind', '-onlyin', root] + lookup,
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                text=True, encoding='utf-8', errors='replace', timeout=12)
    except (OSError, subprocess.TimeoutExpired):
        return 1
    paths = list(dict.fromkeys(result.stdout.splitlines()))
    if not all_results:
        paths = paths[:30000]
    if suffix:
        paths = [path for path in paths
                 if os.path.basename(path).casefold().endswith(suffix)
                 and not os.path.isdir(path)]
    home = os.path.expanduser('~').rstrip('/')
    paths.sort(key=lambda path: rank(path, query, home))
    for path in (paths if all_results else paths[:2000]):
        print(path, flush=False)
    return 0

if __name__ == '__main__':
    sys.exit(main())
