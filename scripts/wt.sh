#!/usr/bin/env bash
# Un dossier (worktree), une base MySQL et un port par ticket — voir CONTRIBUTING.md §5.
#
#   scripts/wt.sh new <numéro> <branche>     crée le worktree et la base
#   scripts/wt.sh ls                         liste les worktrees de tickets
#   scripts/wt.sh info <numéro>              dossier, branche, base et adresse du ticket
#   scripts/wt.sh run <numéro>               lance l'application du ticket
#   scripts/wt.sh test <numéro> [options]    lance les tests (options passées à Maven)
#   scripts/wt.sh sql <numéro> "<requête>"   exécute une requête dans la base du ticket
#   scripts/wt.sh rm <numéro> [--force]      supprime le worktree et sa base
#
# La connexion passe par des variables d'environnement : aucun fichier n'est modifié.
set -euo pipefail

die() { echo "wt: $*" >&2; exit 1; }

# Le premier worktree listé est toujours le dossier principal, d'où qu'on lance le script.
MAIN=$(git worktree list --porcelain | sed -n '1s/^worktree //p')
[ -n "$MAIN" ] || die "lancer depuis le dépôt gestion-stages"
WT_ROOT="$MAIN/.worktrees"
HERE="$(cd "$(dirname "$0")/.." && pwd)"

compose() { docker compose -f "$HERE/docker-compose.dev.yml" "$@"; }
mysql_do() { compose exec -T -e MYSQL_PWD=dev db mysql -h127.0.0.1 -uroot --default-character-set=utf8mb4 "$@" </dev/null; }
port_of() { echo $(( 8100 + 10#$1 % 900 )); }
db_of() { echo "gestion_stages_$1"; }
check_num() { [[ "${1:-}" =~ ^[1-9][0-9]*$ ]] || die "numéro de ticket attendu"; }

worktree_of() {
  local d
  for d in "$WT_ROOT/$1"-*; do [ -d "$d" ] && { echo "$d"; return; }; done
  return 1
}
need_worktree() { worktree_of "$1" || die "aucun worktree pour le ticket $1 sur cette machine"; }

start_db() {
  docker info >/dev/null 2>&1 || die "Docker ne répond pas : démarre-le, puis relance"
  compose up -d >/dev/null 2>&1 || die "MySQL ne démarre pas : docker compose -f docker-compose.dev.yml up"
  local _
  for _ in $(seq 1 60); do
    mysql_do -e 'SELECT 1' >/dev/null 2>&1 && return
    sleep 1
  done
  die "MySQL ne répond pas après 60 s : docker compose -f docker-compose.dev.yml logs db"
}

ticket_env() {
  SPRING_DATASOURCE_URL="jdbc:mysql://127.0.0.1:3307/$(db_of "$1")?allowPublicKeyRetrieval=true&useSSL=false"
  export SPRING_DATASOURCE_URL DB_USER=root DB_PASSWORD=dev
  SERVER_PORT=$(port_of "$1"); export SERVER_PORT
}

cmd_info() {
  check_num "${1:-}"
  local d; d=$(need_worktree "$1")
  echo "Ticket #$1"
  echo "  dossier  $d"
  echo "  branche  $(git -C "$d" branch --show-current)"
  echo "  base     $(db_of "$1") (127.0.0.1:3307)"
  echo "  adresse  http://localhost:$(port_of "$1")"
}

cmd_new() {
  check_num "${1:-}"
  local num=$1 branch=${2:-} dir
  [ -n "$branch" ] || die "usage : wt.sh new <numéro> <branche>"
  worktree_of "$num" >/dev/null && die "un worktree existe déjà pour le ticket $num"
  dir="$WT_ROOT/${branch##*/}"
  case "${branch##*/}" in "$num"-*) ;; *) die "la branche doit s'appeler <type>/$num-<intention>" ;; esac
  start_db
  git -C "$MAIN" fetch --quiet origin
  mkdir -p "$WT_ROOT"
  if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$branch"; then
    echo "→ reprend la branche locale $branch"
    git -C "$MAIN" worktree add --quiet "$dir" "$branch"
  elif git -C "$MAIN" show-ref --verify --quiet "refs/remotes/origin/$branch"; then
    echo "→ reprend la branche $branch déjà poussée"
    git -C "$MAIN" worktree add --quiet --track -b "$branch" "$dir" "origin/$branch"
  else
    git -C "$MAIN" worktree add --quiet --no-track -b "$branch" "$dir" origin/main
  fi
  mysql_do -e "CREATE DATABASE IF NOT EXISTS $(db_of "$num") CHARACTER SET utf8mb4"
  cmd_info "$num"
}

cmd_ls() {
  local d n found=0
  for d in "$WT_ROOT"/*; do
    [ -d "$d" ] || continue
    n=$(basename "$d"); n=${n%%-*}
    [[ "$n" =~ ^[0-9]+$ ]] || continue
    found=1
    echo "#$n  $(git -C "$d" branch --show-current)  http://localhost:$(port_of "$n")"
  done
  [ "$found" = 1 ] || echo "aucun worktree de ticket"
}

cmd_mvn() {
  local num=$1 d; shift
  check_num "$num"; d=$(need_worktree "$num")
  start_db; ticket_env "$num"
  cd "$d" && exec sh ./mvnw "$@"
}

cmd_sql() {
  check_num "${1:-}"; [ -n "${2:-}" ] || die 'usage : wt.sh sql <numéro> "<requête>"'
  start_db; mysql_do --table "$(db_of "$1")" -e "$2"
}

cmd_rm() {
  check_num "${1:-}"
  local num=$1 d force=${2:-}
  d=$(need_worktree "$num")
  if [ "$force" = --force ]; then
    git -C "$MAIN" worktree remove --force "$d"
  else
    [ -z "$(git -C "$d" status --porcelain)" ] \
      || die "$d a des modifications non commitées (--force pour les perdre)"
    git -C "$MAIN" worktree remove "$d"
  fi
  if docker info >/dev/null 2>&1 && mysql_do -e "DROP DATABASE IF EXISTS $(db_of "$num")" 2>/dev/null; then
    echo "→ worktree et base du ticket $num supprimés (la branche est conservée)"
  else
    echo "→ worktree supprimé ; MySQL est arrêté, la base $(db_of "$num") reste"
  fi
}

case "${1:-}" in
  new) shift; cmd_new "$@" ;;
  ls) cmd_ls ;;
  info) shift; cmd_info "$@" ;;
  run) cmd_mvn "${2:-}" spring-boot:run ;;
  test) n=${2:-}; shift; [ $# = 0 ] || shift; cmd_mvn "$n" test "$@" ;;
  sql) shift; cmd_sql "$@" ;;
  rm) shift; cmd_rm "$@" ;;
  *) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 1 ;;
esac
