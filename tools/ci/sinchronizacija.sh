#!/usr/bin/env bash
# Kas naktį atnaujina fork'o ir privačios saugyklos šakas pagal docs/saugyklu-tvarka.md.
set -euo pipefail

REZIMAS=${1:?nurodyk fork arba privati}
STUMTI=${STUMTI:-1}
PAGRINDINIS_URL=${PAGRINDINIS_URL:-https://github.com/ispell-lt/ispell-lt.git}
FORKAS_URL=${FORKAS_URL:-https://github.com/andriusval/ispell-lt.git}
KLAIDA=0

# Skriptas perjungia šakas ir prideda remote, todėl paleidžiamas tik švariame CI klone.
if [ -z "${GITHUB_ACTIONS:-}" ] && [ -z "${LEISTI_VIETOJE:-}" ]; then
  echo "Paleisk per workflow arba nustatyk LEISTI_VIETOJE=1 laikinoje kopijoje." >&2
  exit 2
fi

# Vietinis paleidimas neturi keisti naudotojo git tapatybės, todėl ji nustatoma tik CI.
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  git config user.name "github-actions[bot]"
  git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
fi

klausimas() {
  echo "::error::$1. $2"
  KLAIDA=1
  [ "$STUMTI" = 1 ] && [ -n "${GH_TOKEN:-}" ] || return 0
  # Ta pati klaida kartojasi kas naktį, todėl naujas klausimas kuriamas tik tada, kai atviro tokio nėra.
  local atviri
  atviri=$(gh issue list --state open --search "\"$1\" in:title" --json number --jq '.[].number' 2> /dev/null) || atviri=klaida
  if [ -z "$atviri" ]; then
    gh issue create --title "$1" --body "$2" || echo "::warning::Klausimo sukurti nepavyko."
  fi
}

stumti() {
  if [ "$STUMTI" = 1 ]; then git push origin "$1"; else echo "bandymas: git push origin $1"; fi
}

turi() { git rev-parse -q --verify "refs/remotes/origin/$1" > /dev/null; }

# Šaka yra šaltinio kopija, todėl ji tik pasukama pirmyn ir niekada neperrašoma.
kopija() {
  local saltinis=$1 saka=$2
  if ! turi "$saka"; then
    stumti "$saltinis:refs/heads/$saka"
  elif [ "$(git rev-parse "origin/$saka")" = "$(git rev-parse "$saltinis")" ]; then
    echo "$saka jau sutampa su $saltinis."
  elif git merge-base --is-ancestor "origin/$saka" "$saltinis"; then
    stumti "$saltinis:refs/heads/$saka"
  else
    klausimas "Sinchronizacija: $saka nesutampa su $saltinis" "Šakoje $saka yra commit'ų, kurių nėra $saltinis. Kopija neatnaujinta; sutvarkyk šaką ranka."
  fi
}

# Šakoje yra savų commit'ų, todėl šaltinis į ją sujungiamas merge commit'u.
sujungti() {
  local saltinis=$1 saka=$2
  if ! turi "$saka"; then
    echo "Šakos $saka nėra, sujungimas praleistas."
  elif git merge-base --is-ancestor "$saltinis" "origin/$saka"; then
    echo "$saka jau turi $saltinis."
  else
    git checkout -q -B "$saka" "origin/$saka"
    if git merge --no-edit -m "Sinchronizacija: $saltinis sujungtas į $saka" "$saltinis"; then
      stumti "HEAD:refs/heads/$saka"
    else
      git merge --abort
      klausimas "Sinchronizacija: $saltinis nesujungiamas į $saka" "Sujungiant kilo konfliktas. Sujunk $saltinis į $saka ranka."
    fi
  fi
}

case "$REZIMAS" in
  fork)
    git remote add pagrindinis "$PAGRINDINIS_URL" 2> /dev/null || git remote set-url pagrindinis "$PAGRINDINIS_URL"
    git fetch -q pagrindinis master
    kopija pagrindinis/master master
    sujungti pagrindinis/master dev
    ;;
  privati)
    git remote add forkas "$FORKAS_URL" 2> /dev/null || git remote set-url forkas "$FORKAS_URL"
    git fetch -q forkas
    kopija forkas/master master
    if git rev-parse -q --verify refs/remotes/forkas/dev > /dev/null; then
      sujungti forkas/dev dev
    else
      echo "Fork'e šakos dev nėra, sujungimas praleistas."
    fi
    ;;
  *)
    echo "Nežinomas režimas: $REZIMAS" >&2
    exit 2
    ;;
esac

exit "$KLAIDA"
