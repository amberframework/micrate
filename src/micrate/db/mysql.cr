module Micrate::DB
  class Mysql < Dialect
    # MySQL lock names are shared by every database on the server, so the name
    # includes the current database. Runs against different databases on one
    # server then never wait on each other. MySQL caps a lock name at 64
    # characters, so the name carries an MD5 of the database name, 40 in all.
    MIGRATION_LOCK_NAME_SQL = "CONCAT('micrate:', MD5(DATABASE()))"

    def with_migration_lock(connection : ::DB::Connection, &)
      unless connection.scalar("SELECT GET_LOCK(#{MIGRATION_LOCK_NAME_SQL}, 0)") == 1
        Log.info { "Waiting for another micrate run to finish" }
        # A negative timeout waits for as long as the other run takes.
        unless connection.scalar("SELECT GET_LOCK(#{MIGRATION_LOCK_NAME_SQL}, -1)") == 1
          raise MigrationLockUnavailable.new("MySQL refused the micrate migration lock")
        end
      end

      begin
        yield
      ensure
        release_migration_lock { connection.exec("DO RELEASE_LOCK(#{MIGRATION_LOCK_NAME_SQL})") }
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
      db.query_one("SELECT COUNT(*) FROM information_schema.tables WHERE table_schema = DATABASE() AND table_name = 'micrate_db_version'", as: Int64) > 0
    end

    def query_migration_status(migration, db)
      # A migration can have several history rows, and the newest one decides
      # whether it counts as applied. Sort by id because id is the order the rows
      # were written. This tstamp column stores whole seconds, so an apply and a
      # rollback in the same second tie, and MySQL can return either row. Reading
      # the wrong row makes `status` report the wrong state, and it feeds the
      # out-of-order check that can stop `up`.
      db.query_all "SELECT tstamp, is_applied FROM micrate_db_version WHERE version_id=? ORDER BY id DESC LIMIT 1", migration.version, as: {Time, Bool}
    end

    def query_record_migration(migration, is_applied, db)
      db.exec("INSERT INTO micrate_db_version (version_id, is_applied) VALUES (?, ?);", migration.version, is_applied)
    end
  end
end
