#!/usr/bin/env bash
set -uo pipefail
bad=0; ok() { if [ "$1" = 0 ]; then echo "ok    $2"; else echo "FAIL  $2"; bad=1; fi; }
docker network create bk >/dev/null
docker run -d --name live --network bk -e POSTGRES_PASSWORD=made-up-root postgres:17 >/dev/null
for _ in $(seq 60); do docker exec live pg_isready -q -h 127.0.0.1 -U postgres && break; sleep 1; done
docker exec -i live psql -Xq -v ON_ERROR_STOP=1 -U postgres < seed.sql; ok $? 'the made-up database'
ask() { docker exec -i live psql -XqAt -U postgres -c "$1"; }
export BACKUP_NETWORK=bk BACKUP_SSL=disable BACKUP_DATABASE='postgresql://app.owner:[YOUR-PASSWORD]@live:5432/postgres' BACKUP_DATABASE_PASSWORD=made-up-pw BACKUP_LOCK='made up lock words'
s=$(date +%s)
bash backup.sh make made; ok $? "make, $(( $(date +%s) - s )) s"
f=$(ls made/*.gpg); [ "$(ls made | wc -l)" = 1 ]; ok $? 'only the locked file is left'
file "$f"; ! grep -aq 'example.com\|Made-up\|PGDMP' "$f"; ok $? 'nothing readable in it'
printf '%s' 'made up lock words' | gpg --batch -q --pinentry-mode loopback --passphrase-fd 0 -o open.dump -d "$f"; ok $? 'opens with the words'
docker cp -q open.dump live:/tmp/o; ! docker exec live pg_restore -f - /tmp/o | grep -q SECRETTOKEN; ok $? 'nobody signed in is in it'
docker exec live pg_restore -f - /tmp/o | grep -q 'person40@example.com'; ok $? 'the people are in it'
docker exec live pg_restore -f - /tmp/o | grep -q 'CREATE POLICY mine ON public.water'; ok $? 'the rules are in it'
if printf 'wrong words here' | gpg --batch -q --pinentry-mode loopback --passphrase-fd 0 -o no.dump -d "$f" 2>/dev/null; then ok 1 'wrong words'; else ok 0 'wrong words'; fi
bash backup.sh tell yes 123 456; ok $? 'tell yes'; bash backup.sh tell no; ok $? 'tell no'
[ "$(ask 'select string_agg(concat_ws($$,$$, ok, bytes, things), $$ $$ order by id) from public.backups')" = 't,123,456 f' ]; ok $? 'what Admin was told'
# what goes wrong
no() { local w=$1; shift; out=$(env "$@" bash backup.sh make bad 2>&1); r=$?; echo "$out" | sed 's/^/      /'; [ $r != 0 ] && ! grep -qE 'made-up-pw|not-the-pw|made up lock' <<<"$out" && [ -z "$(ls bad 2>/dev/null)" ]; ok $? "$w"; }
no 'a wrong password stops it' BACKUP_DATABASE_PASSWORD=not-the-pw
no 'a short lock stops it' BACKUP_LOCK=short
no 'no address stops it' BACKUP_DATABASE=
no 'the other pooler stops it' BACKUP_DATABASE='postgresql://a@live:6543/postgres'
ask 'alter role "app.owner" nobypassrls' ; ask 'alter table public.water force row level security; alter table public.profiles owner to postgres'
no 'a copy with people left out stops it' A=b
[ -z "$(docker ps -aq --filter name=active-aging-backup)" ]; ok $? 'the box is gone'
echo "days: $(grep days "${GITHUB_OUTPUT:-/dev/null}")"
exit $bad
