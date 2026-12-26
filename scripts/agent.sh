#!/usr/bin/env bash
# Prendre, rendre et terminer un ticket — voir CONTRIBUTING.md §4.
#
#   scripts/agent.sh --list                  tickets prenables, en cours, en attente
#   scripts/agent.sh --capacity              nombre d'agents que cette machine peut encore lancer
#   scripts/agent.sh <numéro>                réserve, crée le worktree, ouvre claude dedans
#   scripts/agent.sh <numéro> --no-launch    réserve et crée le worktree seulement
#   scripts/agent.sh <numéro> --dry-run      vérifie sans rien écrire
#   scripts/agent.sh --release <numéro> [--force]   rend un ticket (--force : pris par un autre)
#   scripts/agent.sh --finish <numéro>       après le merge : libère le ticket et nettoie
#
# Prenable = ouvert, statut/pret, dépendances fermées, aucune surface shared/* déjà occupée.
# La réservation est une référence git (refs/prises/N) : GitHub n'en accepte qu'une, donc deux
# personnes ne peuvent pas obtenir le même ticket, même à la même seconde.
set -euo pipefail

REPO="${GS_REPO:-zerckov/gestion-stages}"
WT="$(cd "$(dirname "$0")" && pwd)/wt.sh"
die() { echo "agent: $*" >&2; exit 1; }
usage() { sed -n '2,15p' "$0" | sed 's/^# \{0,1\}//'; exit 1; }

action=take num="" launch=1 dry=0 force=0
for arg in "$@"; do
  case "$arg" in
    --list) action=list ;;
    --capacity) action=capacity ;;
    --release) action=release ;;
    --finish) action=finish ;;
    --no-launch) launch=0 ;;
    --dry-run) dry=1 ;;
    --force) force=1 ;;
    -*) die "option inconnue « $arg »" ;;
    *) [ -z "$num" ] || die "un seul numéro à la fois"; num=$arg ;;
  esac
done

# ── Capacité de la machine ─────────────────────────────────────────────────────
# Par agent : 2 cœurs et 1,5 Go libres (Maven + application + session), en gardant 700 Mo de marge.
# La mémoire libre tient déjà compte des agents en marche ; les cœurs, non : on retire les worktrees.
if [ "$action" = capacity ]; then
  cores=$(nproc 2>/dev/null || sysctl -n hw.ncpu 2>/dev/null || echo 2)
  if [ -r /proc/meminfo ]; then   # Linux, et Git Bash sous Windows (sans MemAvailable)
    mb=$(awk '/^MemAvailable:/{a=$2} /^MemFree:/{f=$2} END{print int((a ? a : f)/1024)}' /proc/meminfo)
  elif command -v vm_stat >/dev/null; then
    mb=$(vm_stat | awk '/page size of/{p=$8} /^Pages (free|inactive|speculative)/{gsub(/\./,"",$NF); n+=$NF} END{print int(n*p/1048576)}')
  else mb=3072; fi
  busy=$("$WT" ls | grep -c '^#' || true)
  max=$(( cores / 2 )); [ "$max" -ge 1 ] || max=1
  max=${GS_MAX_AGENTS:-$max}
  by_mem=$(( (mb - 700) / 1500 )); [ "$by_mem" -ge 0 ] || by_mem=0
  free=$(( max - busy )); [ "$free" -ge 0 ] || free=0
  [ "$free" -le "$by_mem" ] || free=$by_mem
  echo "Machine : $cores cœurs, $mb Mo de mémoire libre, $busy ticket(s) déjà ouvert(s) ici"
  echo "Agents à lancer maintenant : $free (maximum en même temps : $max)"
  [ "$free" -gt 0 ] || echo "  Termine un ticket ou ferme des applications avant d'en lancer un autre."
  exit 0
fi

command -v gh >/dev/null || die "gh n'est pas installé (https://cli.github.com)"
gh auth status >/dev/null 2>&1 || die "gh n'est pas connecté (gh auth login)"

open_deps_of() {
  gh api "repos/$REPO/issues/$1/dependencies/blocked_by" \
    --jq '[.[] | select(.state == "open") | "#\(.number)"] | join(", ")'
}
# Surfaces shared/* des tickets en cours : « shared/modele #12 », une par ligne.
busy_surfaces() {
  gh issue list -R "$REPO" --state open --label statut/en-cours --limit 200 --json number,labels \
    --jq '.[] | .number as $n | .labels[].name | select(startswith("shared/")) | "\(.) #\($n)"'
}
conflict_of() { # <labels séparés par des virgules> <surfaces occupées>
  local s who out=""
  while read -r s who; do
    [ -n "$s" ] || continue
    case ",$1," in *",$s,"*) out="$out${out:+, }$s ($who)" ;; esac
  done <<<"$2"
  echo "$out"
}

# ── --list ─────────────────────────────────────────────────────────────────────
if [ "$action" = list ]; then
  [ -z "$num" ] || die "--list ne prend pas de numéro"
  rows=$(gh issue list -R "$REPO" --state open --limit 500 --json number,title,labels,assignees --jq '
    .[] | ([.labels[].name]) as $l | select(($l | index("parent")) | not)
    | [ ([$l[] | select(startswith("file/")) | ltrimstr("file/") | tonumber] | min // 99), .number,
        (if ($l | index("statut/en-cours")) then "en-cours" elif ($l | index("statut/bloque")) then "bloque"
         elif ($l | index("statut/pret")) then "pret" else "autre" end),
        "," + ($l | join(",")),
        ([.assignees[].login] | join(", ") | if . == "" then "?" else . end),
        .title ] | @tsv')
  rows=$(printf '%s\n' "$rows" | sort -t"$(printf '\t')" -k1,1n -k2,2n)
  surfaces=$(busy_surfaces)
  ready="" waiting="" busy="" blocked="" other=""
  while IFS=$'\t' read -r pos n st labels who title; do
    [ -n "$n" ] || continue
    line="  #$n  $title"
    [ "$pos" = 99 ] || line="$line  [file/$pos]"
    case "$st" in
      pret)
        # Dépendances illisibles (réseau) : jamais prenable par défaut.
        why=$(open_deps_of "$n" 2>/dev/null </dev/null) || why="dépendances illisibles, relancer"
        [ -n "$why" ] || why=$(conflict_of "$labels" "$surfaces")
        if [ -z "$why" ]; then
          shared=$(printf '%s' "$labels" | tr ',' '\n' | grep '^shared/' | paste -sd ' ' - || true)
          ready="$ready$line${shared:+  ($shared)}"$'\n'
        else waiting="$waiting$line — attend $why"$'\n'; fi ;;
      en-cours) busy="$busy$line — pris par $who"$'\n' ;;
      bloque) blocked="$blocked$line"$'\n' ;;
      autre) other="$other$line"$'\n' ;;
    esac
  done <<<"$rows"
  echo "Tickets prenables ($REPO) :"
  printf '%s' "${ready:-  aucun
}"
  [ -z "$busy" ] || printf '\nEn cours :\n%s' "$busy"
  [ -z "$waiting" ] || printf '\nPrêts, mais en attente :\n%s' "$waiting"
  [ -z "$blocked" ] || printf '\nBloqués :\n%s' "$blocked"
  [ -z "$other" ] || printf '\nPas encore prêts (sans statut/pret) :\n%s' "$other"
  exit 0
fi

[ -n "$num" ] || usage
[[ "$num" =~ ^[1-9][0-9]*$ ]] || die "le numéro de ticket doit être un entier"

unlock() { gh api -X DELETE "repos/$REPO/git/refs/prises/$num" >/dev/null 2>&1 || true; }
give_back() {
  gh issue edit "$num" -R "$REPO" --remove-label statut/en-cours --add-label statut/pret --remove-assignee @me >/dev/null || true
  unlock
}

# Nom de branche calculé par le jq de gh, identique sur toutes les machines.
info=$(gh issue view "$num" -R "$REPO" --json title,state,labels,assignees,url --jq '
  ([.labels[].name]) as $l
  | (.title | ascii_downcase
      | gsub("[àâäÀÂÄ]";"a") | gsub("[éèêëÉÈÊË]";"e") | gsub("[îïÎÏ]";"i") | gsub("[ôöÔÖ]";"o")
      | gsub("[ùûüÙÛÜ]";"u") | gsub("[çÇ]";"c") | gsub("[^a-z0-9]+";" ")
      | [split(" ")[] | select(length > 2)
         | select(IN("les","des","une","pour","dans","avec","sur","par","aux","est","qui") | not)]
      | .[0:4] | join("-") | if . == "" then "ticket" else . end) as $slug
  | ([$l[] | select(startswith("type/")) | ltrimstr("type/")] | first // "feat") as $type
  | [ .state, "," + ($l | join(",")) + ",", "\($type)/'"$num"'-\($slug)",
      ([.assignees[].login] | join(",") | if . == "" then "?" else . end),
      (if (.url | contains("/pull/")) then "pr" else "ticket" end), .title ] | @tsv' 2>/dev/null) \
  || die "ticket #$num introuvable dans $REPO"
IFS=$'\t' read -r state labels branch who kind title <<<"$info"
has() { case "$labels" in *",$1,"*) return 0 ;; *) return 1 ;; esac; }
[ "$kind" = ticket ] || die "#$num est une pull request, pas un ticket"
echo "Ticket #$num — $title"

# ── --release ──────────────────────────────────────────────────────────────────
if [ "$action" = release ]; then
  me=$(gh api user --jq .login)
  [ "$state" = OPEN ] || die "le ticket #$num est fermé (--finish pour nettoyer)"
  case ",$who," in
    *",$me,"*|",?,") ;;
    *) [ "$force" = 1 ] || die "#$num est pris par $who, pas par toi : demande-lui avant d'utiliser --force" ;;
  esac
  if [ "$who" != "?" ] && [ "$force" = 1 ]; then
    gh issue edit "$num" -R "$REPO" --remove-assignee "$who" >/dev/null
  fi
  give_back
  gh issue comment "$num" -R "$REPO" --body "Rendu par $me. Branche : \`$branch\` (si elle a été poussée, le prochain la reprend)." >/dev/null
  echo "→ #$num est de nouveau prenable. Le worktree local n'est pas supprimé (scripts/wt.sh rm $num)."
  exit 0
fi

# ── --finish ───────────────────────────────────────────────────────────────────
if [ "$action" = finish ]; then
  [ "$state" = CLOSED ] || die "le ticket #$num est encore ouvert : --finish s'utilise après le merge"
  if has statut/en-cours; then gh issue edit "$num" -R "$REPO" --remove-label statut/en-cours >/dev/null; fi
  unlock
  if "$WT" info "$num" >/dev/null 2>&1; then "$WT" rm "$num"; fi
  echo "→ #$num terminé"
  exit 0
fi

# ── Prendre ────────────────────────────────────────────────────────────────────
[ "$state" = OPEN ] || die "le ticket #$num est fermé"
if has parent; then die "#$num est un ticket parent : prends un de ses sous-tickets"; fi
if has statut/en-cours; then die "#$num est déjà pris par $who"; fi
if has statut/bloque; then die "#$num est bloqué : lis son dernier commentaire"; fi
has statut/pret || die "#$num n'a pas le label statut/pret : son contenu n'est pas validé"
deps=$(open_deps_of "$num") || die "dépendances de #$num illisibles, relance"
[ -z "$deps" ] || die "#$num attend des tickets encore ouverts : $deps"
surfaces=$(busy_surfaces) || die "tickets en cours illisibles, relance"
clash=$(conflict_of "$labels" "$surfaces")
[ -z "$clash" ] || die "#$num touche une surface déjà occupée : $clash"

if [ "$dry" = 1 ]; then
  echo "Prenable. Serait fait : réservation, statut/en-cours, worktree sur $branch"
  exit 0
fi
if "$WT" info "$num" >/dev/null 2>&1; then
  die "un ancien worktree du ticket $num existe ici : regarde son contenu, puis scripts/wt.sh rm $num"
fi

sha=$(gh api "repos/$REPO/git/ref/heads/main" --jq .object.sha)
if ! out=$(gh api "repos/$REPO/git/refs" -f ref="refs/prises/$num" -f sha="$sha" 2>&1); then
  case "$out" in
    *"already exists"*) die "#$num vient d'être pris par quelqu'un d'autre (si personne ne l'a : --release $num)" ;;
    *) die "réservation impossible : $out" ;;
  esac
fi
abort() { trap - EXIT INT TERM; give_back; echo "→ réservation de #$num annulée" >&2; exit 1; }
trap abort EXIT INT TERM
gh issue edit "$num" -R "$REPO" --add-label statut/en-cours --remove-label statut/pret --add-assignee @me >/dev/null
"$WT" new "$num" "$branch"
gh issue comment "$num" -R "$REPO" --body "Pris — branche \`$branch\`" >/dev/null
trap - EXIT INT TERM
echo "→ #$num est à toi"

[ "$launch" = 1 ] || exit 0
command -v claude >/dev/null || die "claude n'est pas installé : ouvre ton agent dans le dossier ci-dessus et écris « Implémente le ticket #$num »"
cd "$(git worktree list --porcelain | sed -n '1s/^worktree //p')/.worktrees/${branch##*/}"
exec claude "Implémente le ticket #$num."
