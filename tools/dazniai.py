#!/usr/bin/env python3
"""
Sudaro etc/myspell/dazniai.txt: žodžių dažnumo klases (1-9), kurias surinkti.py įrašo į Hunspell paketų lauką fr:.

DLKT ir knygų dažniai paverčiami dažniu milijonui žodžių ir sveriami po lygiai, kad nė vienas šaltinis nenustelbtų kito.
Klasė yra visų žodžio formų dažnio milijardui žodžių dešimtainis logaritmas.

Naudojimas (reikia pyarrow; prieš tai python3 tools/surinkti.py myspell):
    python3 tools/dazniai.py --dlkt formos.parquet --knygos ci-knygos.parquet

Duomenys yra Hugging Face rinkiniuose andriusval/dlkt-word-frequencies (derived/formos.parquet)
ir andriusval/lithuanian-corpora-ci-forms (data/ci-knygos.parquet).
"""
import argparse
import math
import os
import re
from collections import Counter, defaultdict
from pathlib import Path

import pyarrow.parquet as pq

ISVESTIS = Path("etc/myspell/dazniai.txt")
ANTRASTE = """\
# Žodžių dažnumo klasės nuo 1 (retas) iki 9 (labai dažnas) Hunspell laukui fr:. Žodžiai be klasės yra reti.
# Failą sukuria tools/dazniai.py, ranka jo keisti nereikia.
# Šaltiniai:
# M. Petkevičius, CCLL Lemmatised Frequency Lists, 2025, VDU SITTI, https://hdl.handle.net/20.500.11821/77, CC BY 4.0;
# A. Utka, Wordlist of the Contemporary Corpus of Lithuanian language, 2016, https://hdl.handle.net/20.500.11821/8, CC BY 4.0;
# lietuviškų knygų formų dažniai, https://huggingface.co/datasets/andriusval/lithuanian-corpora-ci-forms.
"""


def ar_visos(w):
    return len(w) > 1 and w.isupper()


def dlkt(kelias):
    # Raktas yra (rašyba, forma), nes vardas ir bendrinis žodis (Rasa, rasa) skaičiuojami atskirai: m, d (didžioji), v (visos didžiosios).
    s = defaultdict(int)
    t = pq.read_table(kelias, columns=["forma", "kiekis"])
    for f, k in zip(t["forma"].to_pylist(), t["kiekis"].to_pylist(), strict=True):
        s["v" if ar_visos(f) else "d" if f[:1].isupper() else "m", f.lower()] += k
    return s


def knygos(kelias):
    s = defaultdict(int)
    kol = ["forma_maz", "leidykla_mazosios", "leidykla_didzioji", "leidykla_visos_didziosios"]
    t = pq.read_table(kelias, columns=kol)
    for f, m, d, v in zip(*(t[k].to_pylist() for k in kol), strict=True):
        for r, k in zip("mdv", (m, d, v), strict=True):
            if k:
                s[r, f] += k
    return s


def ppm(s):
    n = sum(s.values())
    return {k: v * 1e6 / n for k, v in s.items()}


def skaityti_aff(kelias):
    pfx, sfx, kryz = defaultdict(list), defaultdict(lambda: defaultdict(list)), {}
    for e in Path(kelias).read_text(encoding="utf-8").splitlines():
        p = e.split()
        if len(p) < 4 or p[0] not in ("PFX", "SFX"):
            continue
        if len(p) == 4 and p[2] in "YN" and p[3].isdigit():
            kryz[p[1]] = p[2] == "Y"
            continue
        nuimti = "" if p[2] == "0" else p[2]
        prideti = "" if p[3] == "0" else p[3]
        salyga = p[4] if len(p) > 4 else "."
        if p[0] == "PFX":
            pfx[p[1]].append((prideti, re.compile(salyga)))
        else:
            sfx[p[1]][salyga].append((nuimti, prideti))
    sfx = {z: [(re.compile(f"(?:{s})$"), g) for s, g in d.items()] for z, d in sfx.items()}
    return pfx, sfx, kryz


def formos(zodis, zymos, aff):
    pfx, sfx, kryz = aff
    f1, f2 = {zodis}, set()
    for z in zymos:
        for salyga, galunes in sfx.get(z, ()):
            if salyga.search(zodis):
                for nuimti, prideti in galunes:
                    if zodis.endswith(nuimti):
                        (f1 if kryz[z] else f2).add(zodis[:len(zodis) - len(nuimti)] + prideti)
    f = f1 | f2
    for z in zymos:
        for prideti, salyga in pfx.get(z, ()):
            if salyga.match(zodis):
                f |= {prideti + x for x in f1}
    return f


def irasai(dic):
    # To paties žodžio įrašai jungiami, nes Hunspell homonimams reikia vienodos reikšmės.
    s = defaultdict(set)
    for e in Path(dic).read_text(encoding="utf-8").splitlines()[1:]:
        z, _, zymos = e.partition("/")
        if z.isalpha() or (z and not z.startswith("-") and not z[0].isdigit()):
            s[z].update(zymos)
    return s


def rasyba(zodis):
    return "v" if ar_visos(zodis) else "d" if zodis[:1].isupper() else "m"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dlkt", required=True, type=os.path.abspath)
    ap.add_argument("--knygos", required=True, type=os.path.abspath)
    a = ap.parse_args()
    # Santykiniai naudotojo keliai jau paversti absoliučiais, todėl galima pereiti į projekto šaknį.
    os.chdir(Path(__file__).resolve().parent.parent)
    salt = [ppm(dlkt(a.dlkt)), ppm(knygos(a.knygos))]
    bendras = Counter()
    for s in salt:
        for k, v in s.items():
            bendras[k] += v / len(salt)
    ir, aff = irasai("build/myspell/lt_LT.dic"), skaityti_aff("build/myspell/lt_LT.aff")
    turi, kiek = {}, Counter()
    for z, zymos in ir.items():
        r = rasyba(z)
        # Formai, kuri pati yra žodyno žodis, Hunspell ima to žodžio reikšmę.
        turi[z] = [k for x in sorted(formos(z, zymos, aff)) if x == z or x not in ir
                   for k in [(r, x.lower())] if k in bendras]
        kiek.update(turi[z])
    maz = {k[1] for k in kiek if k[0] == "m"}

    def verte(k):
        # Sakinio pradžioje didžiąja rašomas ir bendrinis žodis, todėl vardui skaičiuojamas tik perteklius.
        if k[0] == "d" and k[1] in maz:
            return max(0, bendras[k] - 0.25 * bendras.get(("m", k[1]), 0))
        return bendras[k]

    savos = {z: sum(verte(k) for k in ks if kiek[k] == 1) for z, ks in turi.items()}
    viso = dict.fromkeys(ir, 0.0)
    dal = defaultdict(list)
    for z, ks in turi.items():
        for k in ks:
            if kiek[k] == 1:
                viso[z] += verte(k)
            else:
                dal[k].append(z)
    # Bendra kelių žodžių forma padalijama pagal tai, kaip dažnos tik jiems būdingos formos.
    for k, zs in dal.items():
        v, sv = verte(k), [savos[z] + 0.01 for z in zs]
        for z, x in zip(zs, sv, strict=True):
            viso[z] += v * x / sum(sv)
    klase = {z: min(9, max(0, round(math.log10(1 + v * 1000)))) for z, v in viso.items()}
    with open(ISVESTIS, "w", encoding="utf-8", newline="\n") as f:
        f.write(ANTRASTE)
        for z in sorted(klase):
            if klase[z]:
                f.write(f"{z}\t{klase[z]}\n")
    print(f"{ISVESTIS}: žodžių {len(ir)}, su klase {sum(1 for k in klase.values() if k)}, klasės {sorted(Counter(klase.values()).items())}")


if __name__ == "__main__":
    main()
