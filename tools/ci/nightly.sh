#!/usr/bin/env bash
# Surenka dev žodyną, palygina jį su paskutiniu pagrindinio projekto leidimu ir paskelbia nightly leidimą.
set -euo pipefail

STUMTI=${STUMTI:-1}
PRIVERSTI=${PRIVERSTI:-0}
PAGRINDINIS=${PAGRINDINIS:-ispell-lt/ispell-lt}
ZYMA=nightly
D=${RUNNER_TEMP:-$(mktemp -d)}/nightly

SHA=$(git rev-parse HEAD)
SENAS=$(git ls-remote origin "refs/tags/$ZYMA" | cut -f1)
if [ "$SHA" = "$SENAS" ] && [ "$PRIVERSTI" != 1 ]; then
  echo "dev nepasikeitė nuo paskutinio nightly ($SHA)."
  exit 0
fi

rm -rf "$D" && mkdir -p "$D/rel" "$D/leidimas"
REL=$(gh release view -R "$PAGRINDINIS" --json tagName --jq .tagName)
# Nightly yra kito leidimo bandymas, todėl jau išleista versija padidinama vienetu.
VERSIJA=$(sed -n 's/^VERSION *:= *//p' Makefile)
if [ "$(printf '%s\n' "$VERSIJA" "${REL#rel-}" | sort -V | tail -1)" = "${REL#rel-}" ]; then
  VERSIJA=$(echo "${REL#rel-}" | awk -F. -v OFS=. '{ if (NF < 3) $3 = 0; $NF++; print }')
fi
VERSIJA="$VERSIJA.$(date -u +%Y%m%d)"
make -s VERSION="$VERSIJA" myspell dist-oxt > /dev/null
cp build/myspell/lt_LT.dic build/myspell/lt_LT.aff dist/openoffice/*.oxt "$D/leidimas/"

# Seni leidimai surenkami kitais įrankiais, todėl lyginame su paskelbtu myspell paketu, o ne su žyma.
gh release download "$REL" -R "$PAGRINDINIS" --pattern 'myspell-lt-*.zip' -D "$D/rel"
unzip -oq -j "$D"/rel/myspell-lt-*.zip '*.dic' '*.aff' -d "$D/rel"

formos() {
  local kod
  kod=$(sed -n 's/^SET *//p' "$1.aff" | tr -d '\r')
  unmunch "$1.dic" "$1.aff" 2> /dev/null | iconv -f "${kod:-UTF-8}" -t UTF-8 | LC_ALL=C sort -u
}
formos "$D/rel/$(basename "$D"/rel/*.dic .dic)" > "$D/rel.txt"
formos build/myspell/lt_LT > "$D/dev.txt"
LC_ALL=C comm -13 "$D/rel.txt" "$D/dev.txt" > "$D/naujos-formos.txt"
LC_ALL=C comm -23 "$D/rel.txt" "$D/dev.txt" > "$D/dingusios-formos.txt"
gzip -c "$D/naujos-formos.txt" > "$D/leidimas/naujos-formos.txt.gz"
gzip -c "$D/dingusios-formos.txt" > "$D/leidimas/dingusios-formos.txt.gz"

irasai() { head -1 "$1"; }
{
  echo "Nightly žodynas iš šakos dev, commit'as $SHA, versija $VERSIJA."
  echo
  echo "Palyginimas su pagrindinio projekto leidimu $REL:"
  echo
  echo "| | $REL | dev |"
  echo "|---|--:|--:|"
  echo "| Įrašai | $(irasai "$D"/rel/*.dic) | $(irasai build/myspell/lt_LT.dic) |"
  echo "| Formos | $(wc -l < "$D/rel.txt") | $(wc -l < "$D/dev.txt") |"
  echo
  echo "Naujos formos: $(wc -l < "$D/naujos-formos.txt"), dingusios formos: $(wc -l < "$D/dingusios-formos.txt"). Visi sąrašai yra prisegtuose failuose."
  echo
  echo "Šis leidimas nėra oficialus ir kas naktį perrašomas."
} > "$D/aprasas.md"
cat "$D/aprasas.md"
[ -z "${GITHUB_STEP_SUMMARY:-}" ] || cat "$D/aprasas.md" >> "$GITHUB_STEP_SUMMARY"

if [ "$STUMTI" != 1 ]; then
  echo "bandymas: leidimas nepaskelbtas, failai yra $D/leidimas"
  exit 0
fi
# Leidimas ir jo žyma kuriami iš naujo, kad žyma visada rodytų į paskutinį surinktą commit'ą.
gh release delete "$ZYMA" --cleanup-tag -y 2> /dev/null || true
gh release create "$ZYMA" --prerelease --target "$SHA" --title "Nightly $VERSIJA" --notes-file "$D/aprasas.md" "$D"/leidimas/*
