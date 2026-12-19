#!/usr/bin/env python3
"""
Palygina skirtingose sistemose surinktus žodyno failus ir paketus su pirmuoju aplanku.

Naudojimas: tools/ci/surinkimas.py LINUX KITAS [KITAS ...]
"""
import sys
import tarfile
import zipfile
from pathlib import Path


def turinys(name, data):
    # sutrauka.py rūšiuoja pagal sistemos lokalę, todėl .dic eilučių tvarka gali skirtis, o įrašai turi sutapti.
    if name.endswith(".dic") and "hyph" not in name:
        lines = data.split(b"\n")
        return lines[0], sorted(lines[1:])
    if name.endswith(("lt_LT.aff", "/lt.aff")) or name == "lt.aff":
        return data
    # MS Windows git checkout kitus tekstinius failus gauna su CRLF, o žodyno failai turi likti LF.
    return data.replace(b"\r\n", b"\n")


def failai(root):
    out = {}
    for p in sorted(Path(root).rglob("*")):
        rel = p.relative_to(root).as_posix()
        if p.suffix in (".zip", ".oxt", ".xpi"):
            with zipfile.ZipFile(p) as z:
                for n in z.namelist():
                    out[f"{rel}:{n}"] = turinys(n, z.read(n))
        elif p.name.endswith(".tar.gz"):
            with tarfile.open(p) as t:
                for m in t.getmembers():
                    if m.isfile():
                        out[f"{rel}:{m.name}"] = turinys(m.name, t.extractfile(m).read())
        elif p.is_file():
            out[rel] = turinys(rel, p.read_bytes())
    return out


def main(base, others):
    want = failai(base)
    if not want:
        sys.exit(f"{base}: failų nėra.")
    bad = 0
    for other in others:
        got = failai(other)
        diff = [n for n in sorted(want.keys() | got.keys()) if want.get(n) != got.get(n)]
        for n in diff:
            print(f"{other}: {n} " + ("trūksta" if n not in got else "perteklinis" if n not in want else "skiriasi"))
        print(f"{other}: {len(got)} failų, skirtumų {len(diff)}.")
        bad += len(diff)
    sys.exit(1 if bad else 0)


if __name__ == "__main__":
    if len(sys.argv) < 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2:])
