module Micrate
  # The base class of the errors Micrate raises about migrations, so an
  # application can rescue them in one place.
  class Error < Exception
  end

  # Raised when a migration's SQL fails. The database driver's own error is the
  # `cause`, so its message survives whichever driver is in use.
  class MigrationFailed < Error
    getter migration_version : Int64
    getter migration_name : String

    def initialize(@migration_version : Int64, @migration_name : String, cause : Exception)
      super("Migration #{migration_name} failed: #{cause.message}", cause)
    end
  end

  # Raised when a migration file cannot be turned into statements to run: the
  # section for the requested direction is missing, holds no statement, or ends
  # in the middle of one. Running such a file would change nothing and still be
  # recorded in the history table.
  class InvalidMigration < Error
    getter migration_version : Int64
    getter migration_name : String

    def initialize(@migration_version : Int64, @migration_name : String, problem : String)
      super("Migration #{migration_name} #{problem}")
    end
  end
end
