module Micrate::DB
  # Raised when the database refuses Micrate's migration lock, so no migration
  # runs without it.
  class MigrationLockUnavailable < Exception
  end

  abstract class Dialect
    abstract def query_create_migrations_table(db)
    abstract def has_the_migrations_table?(db) : Bool
    abstract def query_migration_status(migration, db)
    abstract def query_record_migration(migration, is_applied, db)

    # Runs the block while this process holds Micrate's database-wide migration
    # lock, and releases the lock when the block finishes or raises.
    #
    # Two deployments of one application often migrate at the same moment. The
    # lock makes the second wait until the first is done, so it reads the
    # version the first one left and plans nothing twice. The lock belongs to
    # `connection`, so every statement of the run must use that connection.
    abstract def with_migration_lock(connection : ::DB::Connection, &)

    # Runs the block that releases the lock after a run. A failed release only
    # logs: the database drops a session's locks when its connection closes,
    # and raising here would replace the error that ended the run.
    protected def release_migration_lock(&) : Nil
      yield
    rescue error : Exception
      Log.warn(exception: error) { "Could not release the micrate migration lock" }
    end

    def self.from_connection_url(connection_url : String)
      uri = URI.parse(connection_url)
      case uri.scheme
      when "postgresql", "postgres"
        Postgres.new
      when "mysql"
        Mysql.new
      when "sqlite3"
        Sqlite3.new(connection_url)
      else
        raise "Could not infer SQL dialect from connection url #{connection_url}"
      end
    end
  end
end
