require "./spec_helper"
require "yaml"

Spectator.describe Micrate do
  describe "VERSION" do
    it "matches the version in shard.yml" do
      version_in_shard_yml = YAML.parse(File.read(File.join(__DIR__, "..", "shard.yml")))["version"].as_s

      Micrate::VERSION.should eq(version_in_shard_yml)
    end

    it "is the bare version when shard.yml quotes it or adds a comment" do
      Micrate.version_declared_in("name: micrate\nversion: \"0.16.0\"\n").should eq("0.16.0")
      Micrate.version_declared_in("name: micrate\nversion: '0.16.0' # bump\n").should eq("0.16.0")
      Micrate.version_declared_in("name: micrate\nversion: 0.16.0-beta.1 # bump\n").should eq("0.16.0-beta.1")
      Micrate.version_declared_in("name: micrate\nversion: 0.15.1\n").should eq("0.15.1")
    end
  end

  describe "dbversion" do
    it "returns 0 if table is empty" do
      rows = [] of {Int64, Bool}
      Micrate.extract_dbversion(rows).should eq(0)
    end

    it "returns last applied migration" do
      # expect rows to be order by id asc
      rows = [
        {20160101140000, true},
        {20160101130000, true},
        {20160101120000, true},
      ] of {Int64, Bool}

      Micrate.extract_dbversion(rows).should eq(20160101140000)
    end

    it "ignores rolled back versions" do
      rows = [
        {20160101140000, false},
        {20160101140000, true},
        {20160101120000, true},
      ] of {Int64, Bool}

      Micrate.extract_dbversion(rows).should eq(20160101120000)
    end
  end

  describe "up" do
    context "going forward" do
      it "runs all migrations if starting from clean db" do
        plan = Micrate.migration_plan(sample_migrations, 0, 20160523142316, :forward)
        plan.should eq([20160523142308, 20160523142313, 20160523142316])
      end

      it "skips already performed migrations" do
        plan = Micrate.migration_plan(sample_migrations, 20160523142308, 20160523142316, :forward)
        plan.should eq([20160523142313, 20160523142316])
      end
    end

    context "going backwards" do
      it "skips already performed migrations" do
        plan = Micrate.migration_plan(sample_migrations, 20160523142316, 20160523142308, :backwards)
        plan.should eq([20160523142316, 20160523142313])
      end
    end

    describe "detecting unordered migrations" do
      it "fails if there are unapplied migrations with older timestamp than current version" do
        migrations = {
          20160523142308 => false,
          20160523142313 => true,
          20160523142316 => false,
        }

        error_raised_by(Micrate::UnorderedMigrationsException) do
          Micrate.migration_plan(migrations, 20160523142313, 20160523142316, :forward)
        end
      end
    end
  end

  describe "Micrate::Runner and Micrate::DB compatibility" do
    it "allows instantiating Runner with custom connection url" do
      runner = Micrate::Runner.new("sqlite3:test.db")
      runner.connection_url.should eq("sqlite3:test.db")
    end

    it "provides backwards compatible Micrate::DB facade" do
      original_url = Micrate.connection_url
      begin
        Micrate::DB.connection_url = "sqlite3:test_facade.db"
        Micrate::DB.connection_url.should eq("sqlite3:test_facade.db")
        Micrate.connection_url.should eq("sqlite3:test_facade.db")
        Micrate.default_runner.connection_url.should eq("sqlite3:test_facade.db")
      ensure
        Micrate.connection_url = original_url
      end
    end
  end
end

def sample_migrations
  {
    20160523142308 => true,
    20160523142313 => true,
    20160523142316 => true,
  }
end

Spectator.describe Micrate do
  describe ".create" do
    it "writes a migration that up and down both accept" do
      with_a_temporary_project do |runner, database|
        Micrate.create("add_authors", Micrate.migrations_dir, Time.utc(2026, 1, 1))

        runner.up(database)
        expect(runner.dbversion(database)).to eq(20260101000000)

        runner.down(database)
        expect(runner.dbversion(database)).to eq(0)
      end
    end
  end

  describe "errors" do
    it "raises errors under Micrate::Error for unordered migrations, a missing version and nothing to roll back" do
      expect { Micrate.migration_plan({20160101120000_i64 => false, 20160101130000_i64 => true}, 20160101130000_i64, 20160101130000_i64, :forward) }.to raise_error(Micrate::Error)
      expect(Micrate::UnorderedMigrationsException.new([1_i64])).to be_a(Micrate::Error)

      with_a_temporary_project do |runner, database|
        expect { Micrate::Migration.from_version(99999999999999) }.to raise_error(Micrate::MigrationNotFound, "Migration 99999999999999 not found")
        expect { runner.down(database) }.to raise_error(Micrate::NoPreviousVersion, "no previous version found")
      end
    end
  end
end

Spectator.describe Micrate do
  describe ".migrations_by_version" do
    it "raises when two files carry one version and names both files" do
      with_a_temporary_project do |_runner, _database|
        write_migration_file(20260101000000, "-- +micrate Up\nSELECT 1;\n")
        File.write("db/migrations/20260101000000_other_branch.sql", "-- +micrate Up\nSELECT 2;\n")

        error = error_raised_by(Micrate::DuplicateMigrationVersion) { Micrate.migrations_by_version }

        expect(error.migration_version).to eq(20260101000000)
        expect(error.list_of_file_names).to eq(["20260101000000_example.sql", "20260101000000_other_branch.sql"])
        expect(error.message.to_s).to contain("20260101000000_example.sql and 20260101000000_other_branch.sql")
      end
    end

    it "returns every file by its version when the versions differ" do
      with_a_temporary_project do |_runner, _database|
        write_migration(20260101000000, "SELECT 1;")
        write_migration(20260102000000, "SELECT 2;")

        expect(Micrate.migrations_by_version.keys.sort!).to eq([20260101000000, 20260102000000])
      end
    end
  end

  describe ".extract_applied_versions" do
    it "returns the versions whose newest history row says applied" do
      rows = [
        {20160101140000, false},
        {20160101140000, true},
        {20160101130000, true},
        {20160101120000, true},
        {20160101120000, false},
        {20160101120000, true},
      ] of {Int64, Bool}

      Micrate.extract_applied_versions(rows).should eq([20160101130000, 20160101120000])
    end
  end
end
