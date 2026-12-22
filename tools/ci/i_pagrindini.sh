#!/usr/bin/env bash
# Fork'e sujungtą užklausą nusiunčia į pagrindinį projektą pagal docs/saugyklu-tvarka.md.
# Pagal nutylėjimą skriptas tik patikrina šaką ir parodo užklausos tekstą; siunčia tik SIUSTI=1, kai naudotojas tekstą peržiūrėjo.
#
#   tools/ci/i_pagrindini.sh 30
#   KUNAS=kunas.md SIUSTI=1 tools/ci/i_pagrindini.sh 30
set -euo pipefail

PR=${1:?nurodyk užklausos numerį}
SIUSTI=${SIUSTI:-0}
KUNAS=${KUNAS:-}
FORKAS=${FORKAS:-andriusval/ispell-lt}
PAGRINDINIS=${PAGRINDINIS:-ispell-lt/ispell-lt}
FORKO_REMOTE=${FORKO_REMOTE:-origin}
BAZE=${BAZE:-dev}
SAVININKAS=${FORKAS%%/*}

stop() { echo "klaida: $1" >&2; exit 1; }

[ -z "$KUNAS" ] || [ -f "$KUNAS" ] || stop "Nėra teksto failo $KUNAS."
# gh paskyrą gali parinkti tik interaktyvaus shell'o funkcija, todėl skriptas pats patikrina, kas prisijungęs.
KAS=$(gh api user --jq .login) || stop "gh neprisijungęs."
[ "$KAS" = "$SAVININKAS" ] || stop "gh prisijungęs kaip $KAS, o ne $SAVININKAS; nustatyk GH_CONFIG_DIR."
# Perbazuoti commit'ai gauna commit'erio adresą, todėl į viešą fork'ą leidžiamas tik GitHub noreply adresas.
case "$(git config user.email)" in *@users.noreply.github.com) ;; *) stop "git user.email nėra GitHub noreply adresas." ;; esac

INFO=$(gh pr view "$PR" -R "$FORKAS" --json state,baseRefName,headRefName,headRepositoryOwner,title,body,url,mergeCommit)
j() { jq -r "$1" <<< "$INFO"; }
SAKA=$(j .headRefName)
[ "$(j .state)" = MERGED ] || stop "Užklausa $PR dar nesujungta fork'e."
[ "$(j .baseRefName)" = "$BAZE" ] || stop "Užklausa $PR sujungta ne į $BAZE, o į $(j .baseRefName)."
[ "$(j .headRepositoryOwner.login)" = "$SAVININKAS" ] || stop "Užklausos $PR šaka ne iš $FORKAS."

# Viena šaka gali turėti tik vieną atvirą užklausą pagrindiniame projekte.
ATVIRA=$(gh pr list -R "$PAGRINDINIS" --head "$SAKA" --state open --json url,headRepositoryOwner \
  --jq ".[] | select(.headRepositoryOwner.login == \"$SAVININKAS\") | .url")
[ -z "$ATVIRA" ] || stop "Šaka $SAKA jau turi atvirą užklausą: $ATVIRA"

# Pagrindinio projekto master imamas per FETCH_HEAD, todėl naudotojo remote ir šakos nekeičiamos.
git fetch -q "https://github.com/$PAGRINDINIS.git" master
PM=$(git rev-parse FETCH_HEAD)
git fetch -q "$FORKO_REMOTE" "+refs/heads/$SAKA:refs/remotes/$FORKO_REMOTE/$SAKA" || stop "Fork'e šakos $SAKA nebėra."
SENAS=$(git rev-parse "$FORKO_REMOTE/$SAKA")

# Pagrindinio projekto jau priimti commit'ai (ir su kitu SHA) praleidžiami, todėl lieka tik siunčiami.
NAUJI=(--cherry-pick --right-only "$PM...$SENAS")
[ "$(git rev-list --count --no-merges "${NAUJI[@]}")" -gt 0 ] || stop "Pagrindinis projektas jau turi visus šakos $SAKA commit'us."

# GitHub užklausos commit'ų sąrašas po sujungimo nesikeičia, todėl užklausos commit'ai imami iš merge commit'o.
MERGE=$(j '.mergeCommit.oid // empty')
[ -n "$MERGE" ] || stop "Užklausa $PR neturi merge commit'o."
git fetch -q "$FORKO_REMOTE" "$BAZE"
[ "$(git rev-list --no-walk --parents "$MERGE" | wc -w)" = 3 ] || stop "Užklausa $PR sujungta ne merge commit'u."
# Perbazuoti commit'ai turi kitą SHA, todėl užklausos turinį lyginame pagal patch-id.
# Be konteksto eilučių patch-id nesikeičia, kai pagrindinis projektas pakeitė gretimas eilutes.
pid() { git log -p -U0 --no-merges --format='commit %H' "$@" | git patch-id --stable; }
PR_PID=$(pid "$MERGE^1..$MERGE^2" | cut -d' ' -f1 | sort -u)
[ -n "$PR_PID" ] || stop "Užklausa $PR neturi commit'ų."
# Kiti commit'ai reikštų, kad šaka pradėta nuo dev arba remiasi dar nepriimta užklausa.
SVETIMI=$(pid "${NAUJI[@]}" | awk 'NR == FNR { pr[$1] = 1; next } !($1 in pr) { print $2 }' <(echo "$PR_PID") -)
[ -z "$SVETIMI" ] || stop "Šakoje $SAKA yra commit'ų, kurių nėra užklausoje $PR: $(echo "$SVETIMI" | head -5 | tr '\n' ' '). Jei šaka remiasi kita užklausa, pirma ją turi priimti pagrindinis projektas."

PERBAZUOTI=0
git merge-base --is-ancestor "$PM" "$SENAS" || PERBAZUOTI=1

echo "Pavadinimas: $(j .title)"
echo "Šaka: $SAVININKAS:$SAKA → $PAGRINDINIS master"
if [ "$PERBAZUOTI" = 1 ]; then
  echo "Šaka bus perbazuota ant pagrindinio master ir stumiama į fork'ą su --force-with-lease."
else
  echo "Šaka jau remiasi pagrindinio projekto master."
fi
T=$(mktemp -d)
trap 'git worktree remove --force "$T/medis" 2> /dev/null || true; rm -rf "$T"' EXIT
if [ -n "$KUNAS" ]; then cp "$KUNAS" "$T/kunas.md"; else j .body > "$T/kunas.md"; fi

if [ "$PERBAZUOTI" = 1 ]; then
  # Perbazavimas daromas laikiname darbo medyje, todėl naudotojo darbo medis nesikeičia.
  git worktree add -q --detach "$T/medis" "$SENAS"
  if ! git -C "$T/medis" rebase -q --no-update-refs "$PM"; then
    git -C "$T/medis" rebase --abort
    stop "Šaka $SAKA neperbazuojama be konfliktų. Žodžių temą sugeneruok iš naujo arba perbazuok ranka."
  fi
fi

if [ "$SIUSTI" != 1 ]; then
  echo "Bandymas: niekas nestumta ir užklausa nesukurta. Tekstas:"
  echo
  cat "$T/kunas.md"
  exit 0
fi

[ "$PERBAZUOTI" = 0 ] || git -C "$T/medis" push --force-with-lease="refs/heads/$SAKA:$SENAS" "$FORKO_REMOTE" "HEAD:refs/heads/$SAKA"
URL=$(gh pr create -R "$PAGRINDINIS" --base master --head "$SAVININKAS:$SAKA" --title "$(j .title)" --body-file "$T/kunas.md")
echo "Užklausa: $URL"
