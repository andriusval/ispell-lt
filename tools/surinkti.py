#!/usr/bin/env python3
"""
ispell-lt žodyno ir jo paketų surinkimas. Reikia tik Python 3.8+;
ispell žodynui dar reikia ispell, aspell žodynui -- aspell, Perl ir make.

Naudojimas:
    python3 tools/surinkti.py [VERSION=x.y.z] [tikslas ...]
    py tools/surinkti.py dists           (MS Windows)

Tikslai: all (numatytasis), lietuviu.dict, myspell, lietuviu.hash, install,
aspell, sort, clean, dists, dist-src, dist-myspell, dist-hyph, dist-xpi,
dist-oxt, dist-aspell.
"""
import os
import re
import shutil
import subprocess
import sys
import tarfile
import unicodedata
import zipfile
from pathlib import Path

os.chdir(Path(__file__).resolve().parent.parent)
PY = sys.executable
BUILD, DIST, TMP = Path("build"), Path("dist"), Path("tmp")
# Failai, kurie dedami į kiekvieną Hunspell paketą.
BENDRI = {"README": "README.EN", "AUTHORS": "AUTHORS", "COPYING": "COPYING"}


def makefile_var(name):
    # Versija ir žodynų sąrašas yra tik Makefile, kad make ir šis skriptas naudotų tuos pačius.
    text = Path("Makefile").read_text(encoding="utf-8").replace("\\\n", " ")
    return re.search(rf"^{name}\s*:?=(.*)$", text, re.MULTILINE).group(1).split()


VERSION = makefile_var("VERSION")[0]
DICTS = makefile_var("DICTS")


def run(*args, out=None, **kw):
    print(*args, flush=True)
    r = subprocess.run(args, check=True,
                       stdout=subprocess.PIPE if out else None, **kw)
    if out:
        # MS Windows Python eilutes baigia CRLF, o žodyno failuose turi būti LF.
        Path(out).write_bytes(r.stdout.replace(b"\r\n", b"\n"))
    return r


def need(program):
    if not shutil.which(program):
        sys.exit(f"Nerasta programa {program}.")


def versija(path):
    return Path(path).read_bytes().replace(b"@VERSION@", VERSION.encode("utf-8"))


def zipas(path, files):
    print("zip", path, flush=True)
    path.parent.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(path, "w", zipfile.ZIP_DEFLATED) as z:
        for name, src in files.items():
            if isinstance(src, bytes):
                z.writestr(name, src)
            else:
                z.write(src, name)


def lietuviu_dict():
    data = b"".join(Path(d).read_bytes() for d in DICTS)
    run(PY, "tools/sutrauka.py", input=data, out="lietuviu.dict")


def afiksai(koduote, out):
    run(PY, "tools/ispell2myspell.py", "-c", "etc/myspell/myspell.aff", "-e", koduote, "-s", "lietuviu.aff", out=out)


def skaitmenu_galunes():
    # Hunspell taisyklė priima „1-asis“, o „asis“ ir „-asis“ be skaitmens toliau pabraukia.
    eil = Path("etc/myspell/galunes.txt").read_text(encoding="utf-8").splitlines()
    galunes = dict.fromkeys(g for e in eil if not e.startswith("#") for g in e.split())
    dic = [f"{s}/0" for s in "0123456789"] + [f"-{g}/12" for g in galunes]
    return dic, "\nCOMPOUNDMIN 1\nONLYINCOMPOUND 2\nCOMPOUNDRULE 1\nCOMPOUNDRULE 00*1\n"


def myspell():
    lietuviu_dict()
    d = BUILD / "myspell"
    d.mkdir(parents=True, exist_ok=True)
    galunes, taisykle = skaitmenu_galunes()
    words = Path("lietuviu.dict").read_bytes() + "".join(f"{g}\n" for g in galunes).encode("utf-8")
    (d / "lt_LT.dic").write_bytes(b"%d\n" % words.count(b"\n") + words)
    afiksai("UTF-8", d / "lt_LT.aff")
    # Graikiškos μ nėra Aspell koduotėje, todėl keitimas į mikro ženklą µ dedamas tik Hunspell.
    keitimai = [("μ", "µ"), ("\N{LATIN SMALL LIGATURE FI}", "fi"), ("\N{LATIN SMALL LIGATURE FL}", "fl")]
    # Iš PDF nukopijuotame tekste raidė ir jos diakritinis ženklas būna du atskiri simboliai.
    keitimai += [(unicodedata.normalize("NFD", r), r) for r in "ąčęėįšųūžĄČĘĖĮŠŲŪŽ"]
    # Minkštasis brūkšnelis ir kirčio ženklai žodžio nekeičia.
    nepaisyti = "\N{SOFT HYPHEN}\N{COMBINING GRAVE ACCENT}\N{COMBINING ACUTE ACCENT}\N{COMBINING TILDE}"
    with open(d / "lt_LT.aff", "a", encoding="utf-8", newline="\n") as f:
        f.write(f"\nICONV {len(keitimai)}\n" + "".join(f"ICONV {a} {b}\n" for a, b in keitimai))
        f.write(f"\nIGNORE {nepaisyti}\n")
        f.write(taisykle)


def dic_su_dazniais():
    # Lauką fr: turi tik paketai, nes unmunch, kurį naudoja patikra, jį palaiko afiksų žymomis.
    dic = (BUILD / "myspell/lt_LT.dic").read_text(encoding="utf-8")
    failas = Path("etc/myspell/dazniai.txt")
    if not failas.exists():
        return dic.encode("utf-8")
    eil = failas.read_text(encoding="utf-8").splitlines()
    klases = dict(e.split("\t") for e in eil if not e.startswith("#"))
    out = []
    for e in dic.split("\n"):
        k = klases.get(e.partition("/")[0])
        out.append(f"{e} fr:{k}" if k else e)
    return "\n".join(out).encode("utf-8")


def lietuviu_hash():
    need("buildhash")
    lietuviu_dict()
    run("buildhash", "lietuviu.dict", "lietuviu.aff", "lietuviu.hash")


def install():
    need("ispell")
    lietuviu_hash()
    vv = subprocess.run(["ispell", "-vv"], stdout=subprocess.PIPE, text=True, check=True).stdout
    libdir = re.search(r'LIBDIR = "(.*)"', vv).group(1)
    dst = Path(os.environ.get("DESTDIR", "") + libdir)
    dst.mkdir(parents=True, exist_ok=True)
    for f in ("lietuviu.hash", "lietuviu.aff"):
        print("install", f, dst, flush=True)
        shutil.copyfile(f, dst / f)
        os.chmod(dst / f, 0o644)


ASPELL_TOOLS = ("aspell", "perl", "make", "sh")


def aspell():
    for p in ASPELL_TOOLS:
        need(p)
    lietuviu_dict()
    d = BUILD / "aspell"
    d.mkdir(parents=True, exist_ok=True)
    # Aspell duomenų failus skaito žodyno koduote, o ne UTF-8.
    (d / "lt.dat").write_bytes(Path("etc/aspell/lt.dat").read_text(encoding="utf-8").encode("iso-8859-13"))
    words = Path("lietuviu.dict").read_text(encoding="utf-8")
    (d / "lt.wl").write_bytes(words.encode("iso-8859-13"))
    afiksai("ISO-8859-13", d / "lt_affix.dat")
    (d / "info").write_bytes(versija("etc/aspell/info.in"))
    shutil.copy("tools/proc.pl", d)
    shutil.copy("COPYING", d / "Copyright")
    run("perl", "./proc.pl", cwd=d, env=dict(os.environ, LC_ALL="C"))
    run("sh", "./configure", cwd=d)
    run("make", "lt.rws", cwd=d)
    (d / "proc.pl").unlink()


def sort():
    for f in DICTS:
        run(PY, "tools/sort.py", "-u", "--clean", "--smart", f, out=f + ".sorted")


def clean():
    for d in (BUILD, DIST, TMP):
        shutil.rmtree(d, ignore_errors=True)
    for f in ("lietuviu.dict", "lietuviu.stat", "lietuviu.hash"):
        Path(f).unlink(missing_ok=True)


def sources():
    files = [p for pat in ("AUTHORS", "ChangeLog", "COPYING", "README*", "Makefile", "lietuviu.*")
             for p in Path().glob(pat)]
    files += [p for d in ("etc", "tools") for p in Path(d).rglob("*")]
    skip = re.compile(r"\.(hash|dict|cnt|stat|pyc)$|~$|\.swp$|__pycache__")
    return sorted(p for p in files if p.is_file() and not skip.search(p.as_posix()))


def dist_src():
    path = DIST / "src" / f"ispell-lt-{VERSION}.tar.gz"
    print("tar", path, flush=True)
    path.parent.mkdir(parents=True, exist_ok=True)
    with tarfile.open(path, "w:gz") as t:
        for f in sources():
            t.add(f, f"ispell-lt-{VERSION}/{f.as_posix()}")


def dist_myspell():
    myspell()
    files = {
        "lt_LT.dic": dic_su_dazniais(),
        "lt_LT.aff": BUILD / "myspell/lt_LT.aff",
        **BENDRI,
        "ChangeLog": "ChangeLog",
        "dictionary.lst": "etc/myspell/dictionary.lst",
    }
    zipas(DIST / "myspell" / f"myspell-lt-{VERSION}.zip",
          {f"myspell-lt-{VERSION}/{name}": src for name, src in files.items()})


def dist_hyph():
    zipas(DIST / "hyph" / "hyph_lt_LT.zip", {
        "hyph_lt_LT.dic": "etc/hyph/hyph_lt.dic.utf-8",
        "README_hyph_lt_LT.txt": "etc/hyph/README_hyph_lt.txt",
    })


def dist_xpi():
    myspell()
    zipas(DIST / "mozilla" / f"mozilla-spellcheck-lt-{VERSION}.xpi", {
        "dictionaries/lt.dic": dic_su_dazniais(),
        "dictionaries/lt.aff": BUILD / "myspell/lt_LT.aff",
        "manifest.json": versija("etc/mozilla/manifest.json.in"),
        **BENDRI,
    })


def dist_oxt():
    myspell()
    zipas(DIST / "openoffice" / f"openoffice-spellcheck-lt-{VERSION}.oxt", {
        "lt.dic": dic_su_dazniais(),
        "lt.aff": BUILD / "myspell/lt_LT.aff",
        "META-INF/manifest.xml": "etc/openoffice/manifest.xml",
        "dictionaries.xcu": "etc/openoffice/dictionaries.xcu",
        "description.xml": versija("etc/openoffice/description.xml.in"),
        "hyph_lt.dic": "etc/hyph/hyph_lt.dic.utf-8",
        "README_hyph": "etc/hyph/README_hyph_lt.txt",
        **BENDRI,
    })


def dist_aspell():
    aspell()
    t = TMP / "aspell"
    shutil.rmtree(t, ignore_errors=True)
    shutil.copytree(BUILD / "aspell", t)
    (t / "doc").mkdir()
    shutil.copy("README.EN", t / "doc/README")
    for f in ("AUTHORS", "ChangeLog"):
        shutil.copy(f, t)
    run("make", "dist-nogen", cwd=t)
    (DIST / "aspell").mkdir(parents=True, exist_ok=True)
    for f in t.glob("*.tar.bz2"):
        shutil.move(f, DIST / "aspell" / f.name)
    shutil.rmtree(t)


def dists():
    dist_src()
    dist_myspell()
    dist_hyph()
    dist_xpi()
    dist_oxt()
    # aspell paketas neprivalomas, todėl be jo įrankių jis praleidžiamas.
    if all(shutil.which(p) for p in ASPELL_TOOLS):
        dist_aspell()


def all_():
    if shutil.which("buildhash"):
        lietuviu_hash()
    myspell()


TARGETS = {
    "all": all_, "lietuviu.dict": lietuviu_dict, "myspell": myspell,
    "lietuviu.hash": lietuviu_hash, "install": install, "aspell": aspell, "sort": sort,
    "clean": clean, "dists": dists, "dist-src": dist_src, "dist-myspell": dist_myspell,
    "dist-hyph": dist_hyph, "dist-xpi": dist_xpi, "dist-oxt": dist_oxt,
    "dist-aspell": dist_aspell,
}
if __name__ == "__main__":
    names = []
    for arg in sys.argv[1:]:
        if arg.startswith("VERSION="):
            VERSION = arg.split("=", 1)[1]
        elif arg in TARGETS:
            names.append(arg)
        else:
            sys.exit(f"Nežinomas tikslas {arg}. Galimi: {', '.join(TARGETS)}.")
    for name in names or ["all"]:
        TARGETS[name]()
