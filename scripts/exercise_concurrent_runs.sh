#!/usr/bin/env bash
# Starts two `micrate up` runs at the same moment against the database named by
# DATABASE_URL and checks that the pending migration runs exactly once.
#
# Two deployments of one application often migrate at the same time. Without a
# database-wide lock both read the same version, both plan the same migration,
# and both run it: a data change applies twice, or the second run fails half way.
#
# This script creates and drops that database.
set -euo pipefail

: "${DATABASE_URL:?Set DATABASE_URL to a database this script may create and drop}"

repository_root="$(cd "$(dirname "$0")/.." && pwd)"
crystal_compiler="${CRYSTAL:-crystal}"
cli_binary="$repository_root/bin/micrate-cli"
first_migration_version=20260101000000
slow_migration_version=20260102000000
slow_migration_name="${slow_migration_version}_add_first_ledger_entry.sql"

mkdir -p "$repository_root/bin"
(cd "$repository_root" && "$crystal_compiler" build src/micrate-cli.cr -o "$cli_binary")

working_directory="$(mktemp -d)"
trap 'rm -rf "$working_directory"' EXIT
cd "$working_directory"
mkdir -p db/migrations

# The pause keeps the first run inside its migration while the second run
# starts, so the two runs always overlap. Each database spells a pause its own way.
case "$DATABASE_URL" in
  postgres*) pause_statement="SELECT pg_sleep(3);" ;;
  mysql*) pause_statement="DO SLEEP(3);" ;;
  sqlite3*) pause_statement="WITH RECURSIVE counter(n) AS (SELECT 1 UNION ALL SELECT n + 1 FROM counter WHERE n < 20000000) SELECT count(*) FROM counter;" ;;
  *) echo "No pause statement for $DATABASE_URL" >&2; exit 1 ;;
esac

cat > "db/migrations/${first_migration_version}_create_ledger_entries.sql" <<'SQL'
-- +micrate Up
CREATE TABLE ledger_entries (id INTEGER PRIMARY KEY, note VARCHAR(200) NOT NULL);

-- +micrate Down
DROP TABLE ledger_entries;
SQL

"$cli_binary" drop >/dev/null 2>&1 || true
"$cli_binary" create
"$cli_binary" up

cat > "db/migrations/$slow_migration_name" <<SQL
-- +micrate Up
$pause_statement
INSERT INTO ledger_entries (id, note) VALUES (1, 'opening balance');

-- +micrate Down
DELETE FROM ledger_entries WHERE id = 1;
SQL

"$cli_binary" up > first_run.log 2>&1 &
first_run_pid=$!
sleep 0.5
"$cli_binary" up > second_run.log 2>&1 &
second_run_pid=$!

first_run_status=0
wait "$first_run_pid" || first_run_status=$?
second_run_status=0
wait "$second_run_pid" || second_run_status=$?

echo "--- first run (exit $first_run_status)"
cat first_run.log
echo "--- second run (exit $second_run_status)"
cat second_run.log

applied_count="$(cat first_run.log second_run.log | grep -c "OK   $slow_migration_name" || true)"
# The second run must have found the first one still migrating. Without this a
# slow start of the second run would let the script pass with no lock at all.
waited_count="$(grep -c "Waiting for another micrate run to finish" second_run.log || true)"
error_count="$(cat first_run.log second_run.log | grep -ci "error" || true)"

"$cli_binary" drop >/dev/null 2>&1 || true

if (( first_run_status != 0 || second_run_status != 0 )); then
  echo "Both runs must succeed; exits were $first_run_status and $second_run_status" >&2
  exit 1
fi
if (( error_count != 0 )); then
  echo "A run reported an error" >&2
  exit 1
fi
if (( applied_count != 1 )); then
  echo "Expected the slow migration to run once, it ran $applied_count times" >&2
  exit 1
fi
if (( waited_count != 1 )); then
  echo "The second run did not wait for the first, so the runs did not overlap" >&2
  exit 1
fi
echo "Two simultaneous runs applied the pending migration once"
