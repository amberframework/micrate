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

  private def self.verify_unordered_migrations(current, status : Hash(Int, Bool))
    migrations = status.select { |version, is_applied| !is_applied && version < current }
      .keys

    if !migrations.empty?
      raise UnorderedMigrationsException.new(migrations)
    end
  end

  def self.previous_version(current, all_versions)
    all_previous = all_versions.select { |version| version < current }
    if !all_previous.empty?
      return all_previous.max
    end

    if all_versions.includes? current
      # the given version is (likely) valid but we didn't find
      # anything before it.
      # return value must reflect that no migrations have been applied.
      0
    else
      raise NoPreviousVersion.new
    end
  end

  # Raises `DuplicateMigrationVersion` when two files carry the same version.
  def self.migrations_by_version
    list_of_migrations = Dir.entries(migrations_dir)
      .select { |name| File.file? File.join(migrations_dir, name) }
      .select { |name| /^\d+.+\.sql$/ =~ name }
      .sort!
      .map { |name| Migration.from_file(name) }

    list_of_migrations.group_by(&.version).each do |version, list_of_migrations_with_this_version|
      if list_of_migrations_with_this_version.size > 1
        raise DuplicateMigrationVersion.new(version, list_of_migrations_with_this_version.map(&.name))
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

  def self.migration_plan(all_versions : Hash(Int, Bool), current : Int, target : Int, direction)
    verify_unordered_migrations(current, all_versions)

    if direction == :forward
      all_versions.keys
        .sort!
        .select { |v| v > current && v <= target }
    else
      all_versions.keys
        .sort!
        .reverse!
        .select { |v| v <= current && v > target }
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
