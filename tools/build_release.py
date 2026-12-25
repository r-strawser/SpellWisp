"""Build the release zip for a tagged version.

    python tools/build_release.py 0.1.0

The zip is built from the git tag v<version>, never from the working folder, so
uncommitted edits (and the linked dev copy the game may be loading) can't end up in a
release. Output: dist/SpellWisp-<version>.zip with a single SpellWisp/ folder inside,
ready to unzip into Interface\\AddOns.
"""
import re
import subprocess
import sys
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DIST = ROOT / "dist"


def git(*args):
    r = subprocess.run(["git", "-C", str(ROOT), *args], capture_output=True, text=True)
    if r.returncode != 0:
        sys.exit(f"git {' '.join(args)} failed:\n{r.stderr.strip()}")
    return r.stdout


def main():
    if len(sys.argv) != 2 or not re.fullmatch(r"\d+\.\d+\.\d+", sys.argv[1]):
        sys.exit("usage: python tools/build_release.py <version>   e.g. 0.1.0")
    version = sys.argv[1]
    tag = f"v{version}"
    git("rev-parse", "--verify", "--quiet", f"refs/tags/{tag}^{{commit}}")

    toc = git("show", f"{tag}:SpellWisp/SpellWisp.toc")
    m = re.search(r"^## Version: (\S+)", toc, re.M)
    if not m or m.group(1) != version:
        sys.exit(f"{tag} has '## Version: {m.group(1) if m else '?'}' in SpellWisp.toc, expected {version}")

    out = DIST / f"SpellWisp-{version}.zip"
    if out.exists():
        sys.exit(f"{out.name} already exists. A released zip is never rebuilt: delete it first only if it was never published.")
    DIST.mkdir(exist_ok=True)
    git("archive", "--format=zip", "--prefix=SpellWisp/", "-o", str(out),
        f"{tag}:SpellWisp")

    names = zipfile.ZipFile(out).namelist()
    files = [n for n in names if not n.endswith("/")]
    problems = []
    for need in ("SpellWisp/SpellWisp.toc", "SpellWisp/SpellWisp.lua", "SpellWisp/LICENSE"):
        if need not in names:
            problems.append(f"{need} is missing")
    if any(not n.startswith("SpellWisp/") for n in names):
        problems.append("something sits outside the SpellWisp/ folder")
    if problems:
        out.unlink()
        sys.exit("zip rejected: " + "; ".join(problems))

    commit = git("rev-parse", "--short", f"{tag}^{{commit}}").strip()
    print(f"built {out.relative_to(ROOT)} from {tag} ({commit})")
    for n in files:
        print("  " + n)


if __name__ == "__main__":
    main()
