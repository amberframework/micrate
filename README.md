<a href="#command-line">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/brand/hero-dark.svg">
  <img src="docs/brand/hero-light.svg" width="100%" alt="Micrate: change the schema in plain SQL. Gemma, the Amber crew's file handler, guides a glowing crate along a conveyor belt. Beside her a panel types micrate up and shows the migration it applied.">
</picture>
</a>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/badges-dark.svg">
    <img src="docs/brand/badges-light.svg" alt="Plain SQL files. Postgres, MySQL, SQLite3. CLI and Crystal API. MIT license.">
  </picture>
</p>

<p align="center">
  <b>Micrate is a database migration tool written in Crystal.</b><br>
  Write each change as plain SQL with an Up and a Down. Run it from the command line or from your own code.
</p>

## Install

```bash
brew tap amberframework/micrate
brew install micrate
micrate help
```

Or take the standalone binary from the [releases page](https://github.com/amberframework/micrate/releases). Micrate connects to the database named by the `DATABASE_URL` environment variable.

Micrate is Amber V2's migration tool: apps made by [`amber new`](https://github.com/amberframework/amber_cli) run their `.sql` migrations through it. It works in any Crystal project.

## How it works

```mermaid
flowchart LR
  A["db/migrations/*.sql<br/>-- +micrate Up<br/>-- +micrate Down"] -->|micrate up| B[("your database")]
  B --> C["history table<br/>micrate_db_version"]
  C -->|micrate status| D["Applied and Pending"]
  B -->|micrate down / redo| A
  classDef amber fill:#FFF0D7,stroke:#A93D08,color:#211914
  classDef store fill:#A93D08,stroke:#A93D08,color:#FFF9EF
  class A,D amber
  class B,C store
```

It is inspired by [goose](https://bitbucket.org/liamstask/goose/), and some code was ported from there. Micrate supports Postgres, MySQL and SQLite3, and any other database with a [crystal-db](https://github.com/crystal-lang/crystal-db) driver is easy to add.

## Command line

To create a new migration use the `scaffold` subcommand. For example, `micrate scaffold add_users_table` will create a new SQL migration file with a name such as `db/migrations/20160524162446_add_users_table.sql` with a timestamp prefix. The following template is from `master`. Release 0.15.1 generates the section headers without the placeholder statements.

```sql
-- +micrate Up
-- SQL in section 'Up' is executed when this migration is applied.
-- Replace the placeholder below; a section needs at least one statement.
SELECT 1;

-- +micrate Down
-- SQL section 'Down' is executed when this migration is rolled back.
-- Replace the placeholder below; a section needs at least one statement.
SELECT 1;
```

Comments that start with `+micrate` are interpreted by micrate when running your migrations. In this case, the `Up` and `Down` directives are used to indicate which SQL statements must be run when applying or reverting a migration. You can now go along and write your migration like this:

```sql
-- +micrate Up
CREATE TABLE users(id INT PRIMARY KEY, email VARCHAR NOT NULL);

-- +micrate Down
DROP TABLE users;
```
Now run it using `micrate up`. This command will execute all pending migrations:

```
$ micrate up
Migrating db, current version: 0, target: 20160524162947
OK   20160524162446_add_users_table.sql

$ micrate dbversion # at any time you can find out the current version of the database
20160524162446
```

If you ever need to roll back the last migration, you can do so by executing `micrate down`. There's also `micrate redo` which rolls back the last migration and applies it again. Last but not least: use `micrate status` to find out the state of each migration:

```
$ micrate status
Applied At                  Migration
=======================================
2016-05-24 16:31:07 UTC  -- 20160524162446_add_users_table.sql
Pending                  -- 20160524163425_add_address_to_users.sql
```

If using complex statements that might contain semicolons, you must give micrate a hint on how to split the script into separate statements. You can do this with `StatementBegin` and `StatementEnd` directives: (thanks [goose](https://bitbucket.org/liamstask/goose/) for this!)

```
-- +micrate Up
-- +micrate StatementBegin
CREATE OR REPLACE FUNCTION histories_partition_creation( DATE, DATE )
returns void AS $$
DECLARE
  create_query text;
BEGIN
  FOR create_query IN SELECT
      'CREATE TABLE IF NOT EXISTS histories_'
      || TO_CHAR( d, 'YYYY_MM' )
      || ' ( CHECK( created_at >= timestamp '''
      || TO_CHAR( d, 'YYYY-MM-DD 00:00:00' )
      || ''' AND created_at < timestamp '''
      || TO_CHAR( d + INTERVAL '1 month', 'YYYY-MM-DD 00:00:00' )
      || ''' ) ) inherits ( histories );'
    FROM generate_series( $1, $2, '1 month' ) AS d
  LOOP
    EXECUTE create_query;
  END LOOP;  -- LOOP END
END;         -- FUNCTION END
$$
language plpgsql;
-- +micrate StatementEnd
```

## API

To use the Crystal API, add this to your application's `shard.yml`:

```yaml
dependencies:
  micrate:
    github: amberframework/micrate
    version: 0.15.1
```

This allows you to use Micrate's features from Crystal. You'll see the `Micrate` module has an equivalent for every CLI command. If you need to use micrate's CLI without installing the tool (which could be convenient in a CI environment), you can write a runner script as follows:

```crystal
#! /usr/bin/env crystal
#
# To build a standalone command line client, require the
# driver you wish to use and use `Micrate::Cli`.
#

require "micrate"
require "pg"

Micrate::DB.connection_url = "postgresql://..."
Micrate::Cli.run
```

> [!NOTE]
> Release 0.15.1 already includes `Micrate::UnorderedMigrationsException`. On `master` it inherits from the new `Micrate::Error` base class. The runner, `MigrationFailed`, `InvalidMigration`, `DuplicateMigrationVersion` and `MissingMigrationFile` described below are also on `master`. To try them, pin a full commit SHA in `shard.yml` and commit the checksum in `shard.lock`.

To run migrations from your own code without the CLI, give a `Micrate::Runner` its own connection URL:

```crystal
runner = Micrate::Runner.new("postgresql://...")
runner.connect { |db| runner.up(db) }
```

## When a migration fails

On `master`, `micrate up`, `down` and `redo` exit with status 1 when a migration fails, so a
deployment stops there. From Crystal, the same calls raise:

- `Micrate::MigrationFailed` when the database rejects a statement. The driver's
  own error is its `cause`. On PostgreSQL and SQLite the failed migration's
  statements are rolled back and no history row is written for it.
- `Micrate::InvalidMigration` when a file cannot be run: the `Up` or `Down`
  section being run is missing, holds no statement, or its last statement has no
  closing semicolon. Micrate reads every pending file before it runs the first
  one, so nothing has changed when this is raised. For a step that is meant to
  do nothing, write `SELECT 1;`.

Every error Micrate raises about migrations inherits from `Micrate::Error`,
`Micrate::UnorderedMigrationsException` included, so one `rescue` covers them.

Micrate also stops, before changing anything, when:

- two migration files carry the same version (`Micrate::DuplicateMigrationVersion`
  names both files), which happens when two branches each add a migration in
  the same second. Rename the file whose version is not yet in
  `micrate_db_version`, so the one that already ran keeps its history;
- `down` or `redo` is asked to roll back a version whose file is gone
  (`Micrate::MissingMigrationFile`).

`down` returns to the version applied before the current one according to the
history table, so the version it reports afterward is the one the database is
at even when an older file has been removed. A history table that cannot be
read (for example one missing a column) raises the driver's own error; Micrate
creates the table only when the database has none.

Two dashes inside a quoted string or identifier (`'a--b'`) are part of the
statement. Outside quotes they start a comment, as in SQL.

## Contributing

Micrate follows [Amber's contributor process](.github/CONTRIBUTING.md): start from an issue, comment `/claim` on it, then open a pull request that says `Closes #N`. A check on every pull request reads that link. [Questions and help](.github/SUPPORT.md) go to Discord or Discussions, and [security problems](.github/SECURITY.md) go to private reporting.

## Contributors

- [juanedi](https://github.com/juanedi) - creator
- Isaac Sloan and [Dru Jensen](https://github.com/drujensen) - maintainers

<p align="center">
<a href="https://amberframework.org">
<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/brand/amber-lockup-dark.svg">
  <img src="docs/brand/amber-lockup-light.svg" height="64" alt="Amber Framework">
</picture>
</a>
</p>
