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

  # Raised by `down` and `redo` when nothing is applied, so there is no
  # earlier version to return to.
  class NoPreviousVersion < Error
    def initialize
      super("no previous version found")
    end
  end

  # Raised when no migration file carries the requested version.
  class MigrationNotFound < Error
    getter migration_version : Int64

    def initialize(@migration_version : Int64)
      super("Migration #{migration_version} not found")
    end
  end

  # Raised when a migration that was never applied is older than the database's
  # current version. It may have been written against an older schema, so
  # Micrate leaves the choice to a person.
  class UnorderedMigrationsException < Error
    getter :versions

    def initialize(@versions : Array(Int64))
      super("Migrations #{versions.join(", ")} have not been applied and are older than the current version")
    end
  end

  # Raised when two migration files carry the same version. Only one of them
  # could be recorded in the history table, so the other would never run.
  class DuplicateMigrationVersion < Error
    getter migration_version : Int64
    getter list_of_file_names : Array(String)

    def initialize(@migration_version : Int64, @list_of_file_names : Array(String))
      super("Migrations #{list_of_file_names.join(" and ")} share version #{migration_version}. " \
            "Rename one of them so each has its own version")
    end
  end

  # Raised when the database's current version has no migration file, so
  # Micrate has no Down section to roll it back with.
  class MissingMigrationFile < Error
    getter migration_version : Int64

    def initialize(@migration_version : Int64)
      super("The database is at version #{migration_version}, and no migration file with that version " \
            "is in #{Micrate.migrations_dir}. Restore the file before rolling back")
    end
  end
end
