require "./spec_helper"
require "sqlite3"
require "file_utils"

# Tries to take the lock file the way a second micrate process would, without
# waiting. Returns whether the lock was free.
def migration_lock_free?(database_path : String) : Bool
  File.open("#{database_path}.micrate-lock", "w") do |lock_file|
    lock_file.flock_exclusive(blocking: false)
    lock_file.flock_unlock
    true
  rescue IO::Error
    false
  end
end

Spectator.describe Micrate::DB::Sqlite3 do
  describe "#database_path" do
    it "reads a relative path" do
      Micrate::DB::Sqlite3.new("sqlite3:./db/app.sqlite3").database_path.should eq("./db/app.sqlite3")
    end

    it "reads an absolute path and drops connection options" do
      Micrate::DB::Sqlite3.new("sqlite3:///srv/app.sqlite3?journal_mode=wal").database_path.should eq("/srv/app.sqlite3")
    end

    it "is nil for an in-memory database, which no other process can reach" do
      Micrate::DB::Sqlite3.new("sqlite3:%3Amemory%3A").database_path.should be_nil
    end
  end

  describe "#with_migration_lock" do
    it "holds the lock for the whole block and releases it afterward" do
      directory = File.tempname("micrate-lock-spec")
      Dir.mkdir_p(directory)
      database_path = File.join(directory, "app.sqlite3")
      dialect = Micrate::DB::Sqlite3.new("sqlite3:#{database_path}")

      lock_free_inside = true
      DB.connect("sqlite3:#{database_path}") do |connection|
        dialect.with_migration_lock(connection) do
          lock_free_inside = migration_lock_free?(database_path)
        end
      end

      lock_free_inside.should be_false
      migration_lock_free?(database_path).should be_true
    ensure
      FileUtils.rm_rf(directory) if directory
    end

    it "releases the lock when the block raises" do
      directory = File.tempname("micrate-lock-spec")
      Dir.mkdir_p(directory)
      database_path = File.join(directory, "app.sqlite3")
      dialect = Micrate::DB::Sqlite3.new("sqlite3:#{database_path}")

      DB.connect("sqlite3:#{database_path}") do |connection|
        expect_raises(Exception, "migration failed") do
          dialect.with_migration_lock(connection) { raise "migration failed" }
        end
      end

      migration_lock_free?(database_path).should be_true
    ensure
      FileUtils.rm_rf(directory) if directory
    end
  end
end
