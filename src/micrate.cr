require "log"
require "./micrate/*"

module Micrate
  Log = ::Log.for(self)

  def self.db_dir
    "db"
  end

  def self.migrations_dir
    File.join(db_dir, "migrations")
  end

  def self.create(name, dir, time)
    timestamp = time.to_s("%Y%m%d%H%M%S")
    filename = File.join(dir, "#{timestamp}_#{name}.sql")

    migration_template = "\
-- +micrate Up
-- SQL in section 'Up' is executed when this migration is applied.
-- Replace the placeholder below; a section needs at least one statement.
SELECT 1;

-- +micrate Down
-- SQL section 'Down' is executed when this migration is rolled back.
-- Replace the placeholder below; a section needs at least one statement.
SELECT 1;
"

    Dir.mkdir_p dir
    File.write(filename, migration_template)

    filename
  end

  @@connection_url : String? = nil

  # The URL set with `connection_url=`, or else `DATABASE_URL` as it is when
  # this is called, so an app may set the variable after requiring micrate.
  def self.connection_url : String?
    @@connection_url || ENV["DATABASE_URL"]?
  end

  def self.connection_url=(connection_url : String?)
    @@connection_url = connection_url
  end

  def self.default_runner : Runner
    Runner.new(connection_url)
  end

  def self.dbversion(db)
    default_runner.dbversion(db)
  end

  def self.up(db)
    default_runner.up(db)
  end

  def self.down(db)
    default_runner.down(db)
  end

  def self.redo(db)
    default_runner.redo(db)
  end

  def self.migration_status(db)
    default_runner.migration_status(db)
  end

  # Where `version_with_milliseconds` looks for a version it cannot read.
  HISTORY_TABLE_NAME = "micrate_db_version"

  # Versions of 14 digits (`YYYYMMDDHHMMSS`), what `micrate scaffold` writes.
  FOURTEEN_DIGIT_VERSIONS = 10_000_000_000_000_i64..99_999_999_999_999_i64

  # Versions of 17 digits (`YYYYMMDDHHMMSSmmm`, with milliseconds).
  SEVENTEEN_DIGIT_VERSIONS = 10_000_000_000_000_000_i64..99_999_999_999_999_999_i64

  # The moment a version names, written with milliseconds, so versions of
  # either length compare by time:
  #
  # ```
  # Micrate.version_with_milliseconds(20220906195432)    # => 20220906195432000
  # Micrate.version_with_milliseconds(20220907021800909) # => 20220907021800909
  # Micrate.version_with_milliseconds(0)                 # => 0, nothing applied
  # ```
  #
  # Micrate keeps each version as it is written (that is the value stored in
  # the history table) and uses this only to order and compare versions.
  # Raises `InvalidMigrationVersion` for any other value, a negative one
  # included.
  #
  # Versions are `Int64`, not unsigned: `version_id` in the history table is
  # a signed `BIGINT` on every database Micrate supports, and the driver
  # reads it as `Int64`. The ranges below refuse every negative value.
  def self.version_with_milliseconds(version : Int64) : Int64
    return 0_i64 if version == 0
    return version * 1000 if FOURTEEN_DIGIT_VERSIONS.includes?(version)
    return version if SEVENTEEN_DIGIT_VERSIONS.includes?(version)

    raise InvalidMigrationVersion.new(version.to_s, HISTORY_TABLE_NAME)
  end

  # `versions` in the order of the moments they name, earliest first.
  def self.sort_versions_by_moment(versions : Enumerable(Int64)) : Array(Int64)
    versions.to_a.sort_by! { |version| version_with_milliseconds(version) }
  end

  private def self.verify_unordered_migrations(current, status : Hash(Int, Bool))
    moment_of_current = version_with_milliseconds(current.to_i64)
    migrations = status.select { |version, is_applied| !is_applied && version_with_milliseconds(version.to_i64) < moment_of_current }
      .keys

    if !migrations.empty?
      raise UnorderedMigrationsException.new(sort_versions_by_moment(migrations.map(&.to_i64)))
    end
  end

  # The version before `current` by the moment each names, `0` when `current`
  # is the earliest. Raises `NoPreviousVersion` when `current` is not one of
  # `all_versions`.
  def self.previous_version(current : Int64, all_versions : Enumerable(Int64)) : Int64
    moment_of_current = version_with_milliseconds(current)
    all_previous = all_versions.select { |version| version_with_milliseconds(version) < moment_of_current }
    if !all_previous.empty?
      return all_previous.max_by { |version| version_with_milliseconds(version) }
    end

    if all_versions.includes? current
      # the given version is (likely) valid but we didn't find
      # anything before it.
      # return value must reflect that no migrations have been applied.
      0_i64
    else
      raise NoPreviousVersion.new
    end
  end

  # Every migration file, keyed by its version as written, in the order of the
  # moments the versions name.
  #
  # Raises `InvalidMigrationVersion` for a file whose version is not 14 or 17
  # digits, and `DuplicateMigrationVersion` when two files name the same
  # moment, including a 14-digit version and the 17-digit version with `000`
  # milliseconds (`20220906195432` and `20220906195432000`).
  def self.migrations_by_version
    list_of_migrations = Dir.entries(migrations_dir)
      .select { |name| File.file? File.join(migrations_dir, name) }
      .select { |name| /^\d+.+\.sql$/ =~ name }
      .map { |name| Migration.from_file(name) }
      .sort_by! { |migration| {version_with_milliseconds(migration.version), migration.name} }

    list_of_migrations.group_by { |migration| version_with_milliseconds(migration.version) }.each do |_moment, list_of_migrations_at_this_moment|
      if list_of_migrations_at_this_moment.size > 1
        raise DuplicateMigrationVersion.new(list_of_migrations_at_this_moment.first.version, list_of_migrations_at_this_moment.map(&.name))
      end
    end

    list_of_migrations.index_by(&.version)
  end

  def self.migration_plan(status : Hash(Migration, Time?), current : Int, target : Int, direction)
    status = ({} of Int64 => Bool).tap do |h|
      status.each { |migration, migrated_at| h[migration.version] = !migrated_at.nil? }
    end

    migration_plan(status, current, target, direction)
  end

  # The versions to run, in the order to run them, to move from `current` to
  # `target`. Versions are compared by the moment they name, so 14-digit and
  # 17-digit versions interleave by time.
  def self.migration_plan(all_versions : Hash(Int, Bool), current : Int, target : Int, direction)
    verify_unordered_migrations(current, all_versions)

    moment_of_current = version_with_milliseconds(current.to_i64)
    moment_of_target = version_with_milliseconds(target.to_i64)
    list_of_versions = all_versions.keys.sort_by { |version| version_with_milliseconds(version.to_i64) }

    if direction == :forward
      list_of_versions.select do |version|
        moment = version_with_milliseconds(version.to_i64)
        moment > moment_of_current && moment <= moment_of_target
      end
    else
      list_of_versions.reverse!.select do |version|
        moment = version_with_milliseconds(version.to_i64)
        moment <= moment_of_current && moment > moment_of_target
      end
    end
  end

  # The most recent record for each migration specifies
  # whether it has been applied or rolled back.
  # The first version we find that has been applied is the current version.
  def self.extract_dbversion(rows)
    to_skip = [] of Int64

    rows.each do |r|
      version, is_applied = r
      next if to_skip.includes? version

      if is_applied
        return version
      else
        to_skip.push version
      end
    end

    0
  end

  # The versions whose most recent history row says applied, given rows
  # ordered newest first.
  def self.extract_applied_versions(rows) : Array(Int64)
    list_of_versions_already_seen = Set(Int64).new
    list_of_applied_versions = [] of Int64

    rows.each do |row|
      version, is_applied = row
      next unless list_of_versions_already_seen.add?(version)

      list_of_applied_versions.push(version) if is_applied
    end

    list_of_applied_versions
  end
end
