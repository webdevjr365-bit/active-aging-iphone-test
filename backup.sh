#!/usr/bin/env bash
# One locked copy of the database, for .github/workflows/backup.yml.
#
#   backup.sh make <folder>        copies everything, locks the copy, opens the
#                                  locked file again and puts it back into an
#                                  empty throwaway database to prove it's whole
#   backup.sh tell yes <bytes> <things>   says in Admin that it worked
#   backup.sh tell no                     says in Admin that it failed
#
# It needs Docker, gpg, and these settings, which are never shown:
#   BACKUP_DATABASE           Supabase's "Session pooler" address
#   BACKUP_DATABASE_PASSWORD  the database's password
#   BACKUP_LOCK               the words that lock and open the copies
set -euo pipefail

# Copies share this much room on GitHub's free plan, which holds 500 MB. They're
# kept for 30 days, or fewer once they're too big for that.
readonly ROOM=$((400 * 1024 * 1024))
readonly MOST_DAYS=30
readonly LEAST_DAYS=3
# everything the app keeps, and who has an account
readonly SCHEMAS="'public', 'auth'"
# Who is signed in now isn't copied: after a restore people sign in again.
readonly SIGNED_IN=(sessions refresh_tokens flow_state one_time_tokens
  mfa_amr_claims audit_log_entries)
readonly BOX=active-aging-backup

say() { echo "backup: $*"; }
stop() {
  say "$*" >&2
  exit 1
}

# the address, without the place Supabase leaves for the password
address() {
  local a=${BACKUP_DATABASE:-}
  [ -n "$a" ] || stop 'the secret BACKUP_DATABASE is missing'
  [ -n "${BACKUP_DATABASE_PASSWORD:-}" ] ||
    stop 'the secret BACKUP_DATABASE_PASSWORD is missing'
  # a paste can bring a space or a new line along
  a=${a//[[:space:]]/}
  a=${a//'[YOUR-PASSWORD]'/}
  a=${a//':@'/'@'}
  case $a in
    postgres://* | postgresql://*) ;;
    *) stop 'BACKUP_DATABASE has to start with postgresql://' ;;
  esac
  case $a in
    *:6543/*) stop 'BACKUP_DATABASE is the Transaction pooler: use Session pooler' ;;
  esac
  printf '%s' "$a"
}

# a program from the box, on the live database
live() {
  docker exec -i -e PGPASSWORD="$BACKUP_DATABASE_PASSWORD" \
    -e PGSSLMODE="${BACKUP_SSL:-require}" -e PGCONNECT_TIMEOUT=30 \
    "$BOX" "$@"
}

# a question for the throwaway database
copy() { docker exec -i "$BOX" psql -XqAt -v ON_ERROR_STOP=1 -U postgres "$@"; }

box() {
  docker rm -f "$BOX" >/dev/null 2>&1 || true
  docker run -d --name "$BOX" --network "${BACKUP_NETWORK:-bridge}" \
    -e POSTGRES_HOST_AUTH_METHOD=trust "postgres:$1" >/dev/null
  # it answers over TCP only once it's really up
  for _ in $(seq 60); do
    if docker exec "$BOX" pg_isready -q -h 127.0.0.1 -U postgres; then return; fi
    sleep 1
  done
  stop "the throwaway database didn't start"
}

# what goes wrong, without anything out of the tables
quietly() {
  local errors
  errors=$(mktemp)
  if "$@" 2>"$errors"; then return; fi
  grep -vE '^(CONTEXT|DETAIL|COPY)|^psql:.*(CONTEXT|DETAIL)' "$errors" |
    cut -c1-200 | head -n 20 >&2 || true
  return 1
}

readonly TABLES="select string_agg(schemaname || '.' || tablename, ' '
  order by schemaname, tablename) from pg_catalog.pg_tables
  where schemaname in ($SCHEMAS) and (schemaname, tablename)
    is distinct from ('auth', 'schema_migrations')"
readonly THINGS="select coalesce(sum((xpath('/row/c/text()', query_to_xml(
    format('select count(*) as c from %I.%I', schemaname, tablename),
    false, true, '')))[1]::text::bigint), 0)
  from pg_catalog.pg_tables where schemaname in ($SCHEMAS)"

make() {
  local out=$1 url version tables people skip=() t
  url=$(address)
  [ "${#BACKUP_LOCK}" -ge 12 ] || stop 'BACKUP_LOCK needs 12 letters or more'
  mkdir -p "$out"
  local work
  work=$(mktemp -d)
  # shellcheck disable=SC2064
  trap "rm -rf '$work'; docker rm -f $BOX >/dev/null 2>&1 || true" EXIT

  # the copy has to be made and tested by a Postgres as new as the live one
  box 17
  version=$(quietly live psql -XqAt "$url" -c 'show server_version_num') ||
    stop "can't reach the live database"
  version=$((version / 10000))
  if [ "$version" -gt 17 ]; then box "$version"; fi
  say "the live database is Postgres $version"

  tables=$(quietly live psql -XqAt "$url" -c "$TABLES")
  people=$(quietly live psql -XqAt "$url" -c 'select count(*) from auth.users')
  quietly live psql -XqAt "$url" -c \
    "select rolname from pg_catalog.pg_roles where rolname !~ '^pg_'" >"$work/roles"

  for t in "${SIGNED_IN[@]}"; do skip+=("--exclude-table-data=auth.$t"); done
  quietly live pg_dump "$url" --format=custom --no-owner \
    --schema=public --schema=auth --exclude-table=auth.schema_migrations \
    "${skip[@]}" >"$work/open" || stop "the copy couldn't be made"
  say 'copied'

  local file
  file="$out/active-aging-$(TZ=Asia/Singapore date +%F).dump.gpg"
  rm -f "$file"
  gpg --batch --quiet --pinentry-mode loopback --passphrase-fd 3 --symmetric \
    --cipher-algo AES256 --compress-algo none --output "$file" "$work/open" \
    3<<<"$BACKUP_LOCK"
  rm -f "$work/open"
  say 'locked'

  # from here on only the locked file is used, as on the day it's needed
  gpg --batch --quiet --pinentry-mode loopback --passphrase-fd 3 --decrypt \
    --output "$work/again" "$file" 3<<<"$BACKUP_LOCK"
  while read -r t; do
    [ "$t" = postgres ] || echo "create role \"$t\";"
  done <"$work/roles" | quietly copy
  quietly copy <<'SQL'
drop schema public cascade;
create schema extensions;
create extension pgcrypto schema extensions;
create extension pg_trgm schema extensions;
create extension "uuid-ossp" schema extensions;
SQL
  docker cp -q "$work/again" "$BOX:/tmp/again"
  rm -f "$work/again"
  if ! docker exec "$BOX" pg_restore -l /tmp/again | grep -q 'SCHEMA - public'; then
    copy -c 'create schema public'
  fi
  quietly docker exec "$BOX" pg_restore --exit-on-error --no-owner -U postgres \
    -d postgres /tmp/again || stop "the locked copy couldn't be put back"

  [ "$(copy -c "$TABLES")" = "$tables" ] || stop 'a table is missing in the copy'
  # someone can delete their account while it's being copied
  [ "$(copy -c 'select count(*) from auth.users')" -ge $((people - 5)) ] ||
    stop 'people are missing in the copy'

  local bytes days things
  bytes=$(wc -c <"$file" | tr -d ' ')
  things=$(copy -c "$THINGS")
  days=$((ROOM / bytes))
  [ "$days" -le $MOST_DAYS ] || days=$MOST_DAYS
  [ "$days" -ge $LEAST_DAYS ] || days=$LEAST_DAYS
  say "opened again and whole: $things things, $bytes bytes, kept $days days"
  {
    echo "bytes=$bytes"
    echo "things=$things"
    echo "days=$days"
  } >>"${GITHUB_OUTPUT:-/dev/null}"
}

tell() {
  local url ask
  url=$(address)
  case $1 in
    yes) ask="select public.backup_done(true, $(($2)), $(($3)))" ;;
    no) ask='select public.backup_done(false)' ;;
    *) stop 'tell yes, or tell no' ;;
  esac
  trap 'docker rm -f $BOX >/dev/null 2>&1 || true' EXIT
  box 17
  quietly live psql -XqAt "$url" -c "$ask" >/dev/null
  say 'told Admin'
}

BACKUP_DATABASE_PASSWORD=${BACKUP_DATABASE_PASSWORD:-}
BACKUP_DATABASE_PASSWORD=${BACKUP_DATABASE_PASSWORD//[[:space:]]/}
case ${1:-} in
  make) make "${2:?which folder}" ;;
  tell) tell "${2:?yes or no}" "${3:-0}" "${4:-0}" ;;
  *) stop 'make <folder>, or tell yes|no' ;;
esac
