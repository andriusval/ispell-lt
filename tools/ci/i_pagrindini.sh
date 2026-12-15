#!/usr/bin/env bash
# Fork'e sujungtą užklausą be pakeitimų nusiunčia į pagrindinį projektą pagal docs/saugyklu-tvarka.md.
set -euo pipefail

PR=${1:?nurodyk užklausos numerį}
BANDYMAS=${BANDYMAS:-1}
FORKAS=${FORKAS:-andriusval/ispell-lt}
PAGRINDINIS=${PAGRINDINIS:-ispell-lt/ispell-lt}
BAZE=${BAZE:-dev}
SAVININKAS=${FORKAS%%/*}

stop() { echo "::error::$1"; exit 1; }

# Skriptas keičia šakas ir remote, todėl paleidžiamas tik švariame CI klone.
[ -n "${GITHUB_ACTIONS:-}" ] || [ -n "${LEISTI_VIETOJE:-}" ] || stop "Paleisk per workflow arba nustatyk LEISTI_VIETOJE=1 laikinoje kopijoje."
# Vietinis paleidimas neturi keisti naudotojo git tapatybės, todėl ji nustatoma tik CI.
if [ -n "${GITHUB_ACTIONS:-}" ]; then
  git config user.name "github-actions[bot]"
  git config user.email "41898282+github-actions[bot]@users.noreply.github.com"
fi

[ "$BANDYMAS" = 1 ] || [ -n "${PAGRINDINIS_TOKEN:-}" ] || stop "Nėra PAGRINDINIS_TOKEN, todėl užklausos sukurti nepavyktų."

INFO=$(gh pr view "$PR" -R "$FORKAS" --json state,baseRefName,headRefName,headRepositoryOwner,title,body,url)
j() { jq -r "$1" <<< "$INFO"; }
SAKA=$(j .headRefName)
[ "$(j .state)" = MERGED ] || stop "Užklausa $PR dar nesujungta fork'e."
[ "$(j .baseRefName)" = "$BAZE" ] || stop "Užklausa $PR sujungta ne į $BAZE, o į $(j .baseRefName)."
[ "$(j .headRepositoryOwner.login)" = "$SAVININKAS" ] || stop "Užklausos $PR šaka ne iš $FORKAS."

# Viena šaka gali turėti tik vieną atvirą užklausą pagrindiniame projekte.
ATVIRA=$(gh pr list -R "$PAGRINDINIS" --head "$SAKA" --state open --json url,headRepositoryOwner \
  --jq ".[] | select(.headRepositoryOwner.login == \"$SAVININKAS\") | .url")
[ -z "$ATVIRA" ] || stop "Šaka $SAKA jau turi atvirą užklausą: $ATVIRA"

git remote add pagrindinis "https://github.com/$PAGRINDINIS.git" 2> /dev/null || true
git remote add forkas "https://github.com/$FORKAS.git" 2> /dev/null || true
git fetch -q pagrindinis master
git fetch -q forkas "+refs/heads/$SAKA:refs/remotes/forkas/$SAKA" || stop "Fork'e šakos $SAKA nebėra."
git fetch -q forkas "+refs/pull/$PR/head:refs/remotes/forkas/pr-$PR"
SENAS=$(git rev-parse "forkas/$SAKA")

[ "$(git rev-list --count pagrindinis/master.."$SENAS")" -gt 0 ] || stop "Pagrindinis projektas jau turi visus šakos $SAKA commit'us."

# Perbazuoti commit'ai turi kitą SHA, todėl užklausos turinį lyginame pagal patch-id.
pid() { git log -p --no-merges --format='commit %H' "$@" | git patch-id --stable; }
mapfile -t PR_COMMITAI < <(gh api --paginate "repos/$FORKAS/pulls/$PR/commits" --jq '.[].sha')
[ "${#PR_COMMITAI[@]}" -gt 0 ] || stop "Užklausa $PR neturi commit'ų."
# Kiti commit'ai reikštų, kad šaka pradėta nuo dev, ir pagrindinis projektas gautų svetimas temas.
PR_PID=$(pid --no-walk "${PR_COMMITAI[@]}" | cut -d' ' -f1 | sort -u) || stop "Nepavyko perskaityti užklausos $PR commit'ų."
# Pranešime rodomi commit'ų SHA, nes patch-id naudotojui nieko nesako.
SVETIMI=$(pid pagrindinis/master.."$SENAS" | awk 'NR == FNR { pr[$1] = 1; next } !($1 in pr) { print $2 }' <(echo "$PR_PID") -)
[ -z "$SVETIMI" ] || stop "Šakoje $SAKA yra commit'ų, kurių nėra užklausoje $PR: $(echo "$SVETIMI" | head -5 | tr '\n' ' ')"

if git merge-base --is-ancestor pagrindinis/master "$SENAS"; then
  echo "Šaka $SAKA jau remiasi pagrindinio projekto master."
else
  git checkout -q -B "$SAKA" "$SENAS"
  if ! git rebase -q pagrindinis/master; then
    git rebase --abort
    stop "Šaka $SAKA neperbazuojama be konfliktų. Žodžių temą sugeneruok iš naujo arba perbazuok ranka."
  fi
  if [ "$BANDYMAS" = 1 ]; then
    echo "bandymas: git push --force-with-lease=$SAKA:$SENAS forkas $SAKA"
  else
    git push --force-with-lease="$SAKA:$SENAS" forkas "HEAD:refs/heads/$SAKA"
  fi
fi

j .body > kunas.md
echo "Pavadinimas: $(j .title)"
echo "Šaka: $SAVININKAS:$SAKA → $PAGRINDINIS master"
if [ "$BANDYMAS" = 1 ]; then
  echo "bandymas: užklausa nesukurta. Tekstas:"
  cat kunas.md
else
  URL=$(GH_TOKEN="$PAGRINDINIS_TOKEN" gh pr create -R "$PAGRINDINIS" --base master --head "$SAVININKAS:$SAKA" --title "$(j .title)" --body-file kunas.md)
  echo "Užklausa: $URL"
  [ -z "${GITHUB_STEP_SUMMARY:-}" ] || echo "Užklausa pagrindiniame projekte: $URL (iš $(j .url))" >> "$GITHUB_STEP_SUMMARY"
fi
