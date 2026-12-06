module Micrate::DB
  class Postgres < Dialect
    # The advisory lock key Micrate takes for a run. Advisory locks are scoped
    # to one database, so runs against different databases never wait on each
    # other. The value spells "micrat" in ASCII, which keeps it from colliding
    # with small keys an application picks for its own locks.
    MIGRATION_LOCK_KEY = 0x6D6963726174_i64

    def with_migration_lock(connection : ::DB::Connection, &)
      unless connection.scalar("SELECT pg_try_advisory_lock($1)", MIGRATION_LOCK_KEY) == true
        Log.info { "Waiting for another micrate run to finish" }
        connection.exec("SELECT pg_advisory_lock($1)", MIGRATION_LOCK_KEY)
      end

      begin
        yield
      ensure
        release_migration_lock { connection.exec("SELECT pg_advisory_unlock($1)", MIGRATION_LOCK_KEY) }
      end
    end

    def query_create_migrations_table(db)
      db.exec("CREATE TABLE micrate_db_version (
                id serial NOT NULL,
                version_id bigint NOT NULL,
                is_applied boolean NOT NULL,
                tstamp timestamp NULL default now(),
                PRIMARY KEY(id)
              );")
    end

    def has_the_migrations_table?(db) : Bool
      db.query_one("SELECT to_regclass('micrate_db_version') IS NOT NULL", as: Bool)
    end

    def query_migration_status(migration, db)
      # The newest history row decides whether this migration counts as applied.
      # Sort by id, the order the rows were written, as `dbversion` does. tstamp
      # comes from a clock, and two rows can share a time or arrive out of order
      # when the server's clock is adjusted.
      db.query_all "SELECT tstamp, is_applied FROM micrate_db_version WHERE version_id=$1 ORDER BY id DESC LIMIT 1", migration.version, as: {Time, Bool}
    end

    def query_record_migration(migration, is_applied, db)
      db.exec("INSERT INTO micrate_db_version (version_id, is_applied) VALUES ($1, $2);", migration.version, is_applied)
    end
  end
end
