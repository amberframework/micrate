require "db"
require "./db/*"

module Micrate
  class Runner
    getter connection_url : String
    getter dialect : DB::Dialect

    def initialize(connection_url : String? = ENV["DATABASE_URL"]?)
      url = connection_url
      if !url
        raise "No database connection URL is configured. Please set the DATABASE_URL environment variable."
      end
      @connection_url = url
      @dialect = DB::Dialect.from_connection_url(@connection_url)
    end

    def connect
      ::DB.connect(@connection_url)
    end

    def connect(&)
      ::DB.open(@connection_url) do |db|
        yield db
      end
    end

    def get_versions_last_first_order(db)
      db.query_all "SELECT version_id, is_applied from micrate_db_version ORDER BY id DESC", as: {Int64, Bool}
    end

    def create_migrations_table(db)
      dialect.query_create_migrations_table(db)
    end

    def record_migration(migration, direction, db)
      is_applied = direction == :forward
      dialect.query_record_migration(migration, is_applied, db)
    end

    def exec(statement, db)
      db.exec(statement)
    end

    def get_migration_status(migration, db) : Time?
      rows = dialect.query_migration_status(migration, db)

      if !rows.empty? && rows[0][1]
        rows[0][0]
      else
        nil
      end
    end

    # The current version. Creates the history table when the database has
    # none; any other failure to read the table is raised as the driver
    # reports it.
    def dbversion(db)
      unless dialect.has_the_migrations_table?(db)
        create_migrations_table(db)
        return 0
      end

      rows = get_versions_last_first_order(db)
      Micrate.extract_dbversion(rows)
    end

    # `up`, `down` and `redo` read the version, plan and migrate while holding
    # the database-wide migration lock. A run that had to wait reads the version
    # the other run left, so a migration never runs twice.
    def up(db)
      all_migrations = Micrate.migrations_by_version

      if all_migrations.size == 0
        Log.warn { "No migrations found!" }
        return
      end

      with_migration_lock(db) do |connection|
        current = dbversion(connection)
        target = Micrate.sort_versions_by_moment(all_migrations.keys).last
        migrate(all_migrations, current, target, connection)
      end
    end

    def down(db)
      all_migrations = Micrate.migrations_by_version

      with_migration_lock(db) do |connection|
        current = dbversion(connection)
        target = version_to_return_to(current, all_migrations, connection)
        migrate(all_migrations, current, target, connection)
      end
    end

    def redo(db)
      all_migrations = Micrate.migrations_by_version

      with_migration_lock(db) do |connection|
        current = dbversion(connection)
        previous = version_to_return_to(current, all_migrations, connection)

        # Read the Up section before rolling back, so a file that cannot be
        # applied again stops the redo while the migration is still applied.
        if migration_to_redo = all_migrations[current]?
          migration_to_redo.statements(:forward)
        end

        if migrate(all_migrations, current, previous, connection) == :success
          migrate(all_migrations, previous, current, connection)
        end
      end
    end

    # A database lock belongs to one connection, and a `DB::Database` hands
    # each statement whichever pooled connection is free. Check one connection
    # out and run the whole migration on it.
    private def with_migration_lock(db : ::DB::Database, &)
      db.using_connection do |connection|
        dialect.with_migration_lock(connection) { yield connection }
      end
    end

    private def with_migration_lock(connection : ::DB::Connection, &)
      dialect.with_migration_lock(connection) { yield connection }
    end

    def migration_status(db) : Hash(Migration, Time?)
      # ensure that migration table exists
      dbversion(db)
      migration_status(Micrate.migrations_by_version.values, db)
    end

    def migration_status(migrations : Array(Migration), db) : Hash(Migration, Time?)
      ({} of Migration => Time?).tap do |ret|
        migrations.each do |m|
          ret[m] = get_migration_status(m, db)
        end
      end
    end

    # The version a rollback of `current` leaves the database at: the newest
    # applied version below it in the history table, or 0. The history decides,
    # so an applied version whose file is gone is still counted.
    private def version_to_return_to(current : Int, all_migrations : Hash(Int64, Migration), db)
      # With nothing applied, `previous_version` raises as it always has.
      return Micrate.previous_version(current.to_i64, all_migrations.keys) if current == 0

      raise MissingMigrationFile.new(current.to_i64) unless all_migrations.has_key?(current)

      list_of_applied_versions = Micrate.extract_applied_versions(get_versions_last_first_order(db))
      moment_of_current = Micrate.version_with_milliseconds(current.to_i64)
      list_of_earlier_applied_versions = list_of_applied_versions.select { |version| Micrate.version_with_milliseconds(version) < moment_of_current }
      list_of_earlier_applied_versions.max_by? { |version| Micrate.version_with_milliseconds(version) } || 0_i64
    end

    private def migrate(all_migrations : Hash(Int, Migration), current : Int, target : Int, db)
      direction = Micrate.version_with_milliseconds(current.to_i64) < Micrate.version_with_milliseconds(target.to_i64) ? :forward : :backwards

      status = migration_status(all_migrations.values, db)
      plan = Micrate.migration_plan(status, current, target, direction)

      if plan.empty?
        Log.info { "No migrations to run. current version: #{current}" }
        return :nop
      end

      Log.info { "Migrating db, current version: #{current}, target: #{target}" }

      # Read every planned file before running any, so a file that cannot be
      # run stops the whole pass while the database is still untouched.
      list_of_planned_migrations = plan.map do |version|
        migration = all_migrations[version]
        {migration, migration.statements(direction)}
      end

      list_of_planned_migrations.each do |migration, list_of_statements|
        begin
          # Wrap migration in a transaction
          db.transaction do |tx|
            list_of_statements.each do |stmt|
              tx.connection.exec(stmt)
            end

            record_migration(migration, direction, tx.connection)
          end
        rescue error : Exception
          # Drivers raise their own classes (not all under ::DB::Error), so
          # every failure is wrapped; the driver's error stays as the cause.
          raise MigrationFailed.new(migration.version, migration.name, error)
        end

        Log.info { "OK   #{migration.name}" }
      end
      :success
    end
  end

  module DB
    def self.connection_url : String?
      Micrate.connection_url
    end

    def self.connection_url=(url : String?)
      Micrate.connection_url = url
    end

    def self.connect
      Micrate.default_runner.connect
    end

    def self.connect(&)
      Micrate.default_runner.connect do |db|
        yield db
      end
    end
  end
end
