require "./spec_helper"

# amber_cli wrote 17-digit versions (with milliseconds) and `micrate scaffold`
# writes 14-digit ones, so one project can hold both (issue #82).

private def write_named_migration(file_name : String, up_sql : String = "SELECT 1;") : Nil
  File.write("db/migrations/#{file_name}", "-- +micrate Up\n#{up_sql}\n\n-- +micrate Down\nSELECT 1;\n")
end

private def list_of_recorded_versions(database) : Array(Int64)
  database.query_all("SELECT version_id FROM micrate_db_version WHERE is_applied ORDER BY id", as: Int64)
end

Spectator.describe Micrate do
  describe ".version_with_milliseconds" do
    context "at the boundary: the shortest version, 14 digits" do
      it "adds 000 milliseconds" do
        expect(Micrate.version_with_milliseconds(20220906195432_i64)).to eq(20220906195432000_i64)
      end
    end

    context "at the boundary: the longest version, 17 digits" do
      it "keeps the version as written" do
        expect(Micrate.version_with_milliseconds(20220907021800909_i64)).to eq(20220907021800909_i64)
      end
    end

    context "at the boundary: nothing applied" do
      it "reads 0 as 0" do
        expect(Micrate.version_with_milliseconds(0_i64)).to eq(0_i64)
      end
    end

    context "just past the boundary: a negative version whose text is 14 characters" do
      it "raises InvalidMigrationVersion naming the history table" do
        error = error_raised_by(Micrate::InvalidMigrationVersion) { Micrate.version_with_milliseconds(-2022090619543_i64) }

        expect(error.written_version).to eq("-2022090619543")
        expect(error.found_in).to eq("micrate_db_version")
      end
    end

    context "just past the boundary: one below the smallest 14-digit and one above the largest 17-digit version" do
      it "raises InvalidMigrationVersion" do
        [9_999_999_999_999_i64, 100_000_000_000_000_000_i64].each do |version|
          error = error_raised_by(Micrate::InvalidMigrationVersion) { Micrate.version_with_milliseconds(version) }

          expect(error.written_version).to eq(version.to_s)
        end
      end
    end

    context "at the boundary: the smallest and largest 14-digit and 17-digit versions" do
      it "reads each" do
        expect(Micrate.version_with_milliseconds(10_000_000_000_000_i64)).to eq(10_000_000_000_000_000_i64)
        expect(Micrate.version_with_milliseconds(99_999_999_999_999_i64)).to eq(99_999_999_999_999_000_i64)
        expect(Micrate.version_with_milliseconds(10_000_000_000_000_000_i64)).to eq(10_000_000_000_000_000_i64)
        expect(Micrate.version_with_milliseconds(99_999_999_999_999_999_i64)).to eq(99_999_999_999_999_999_i64)
      end
    end

    context "just past the boundary: 13, 15, 16 and 18 digits" do
      it "raises InvalidMigrationVersion naming the history table" do
        [2022090619543_i64, 202209061954320_i64, 2022090619543200_i64, 202209061954320000_i64].each do |version|
          error = error_raised_by(Micrate::InvalidMigrationVersion) { Micrate.version_with_milliseconds(version) }

          expect(error.written_version).to eq(version.to_s)
          expect(error.found_in).to eq("micrate_db_version")
          expect(error.message.to_s).to start_with("micrate_db_version carries version \"#{version}\" (#{version.to_s.size} characters).")
        end
      end
    end
  end

  describe ".migration_plan" do
    it "interleaves 14-digit and 17-digit versions by the moment they name" do
      versions = {
        20220907021800909_i64 => false,
           20220906195432_i64 => false,
           20220908000000_i64 => false,
      }

      plan = Micrate.migration_plan(versions, 0, 20220908000000_i64, :forward)

      expect(plan).to eq([20220906195432_i64, 20220907021800909_i64, 20220908000000_i64])
    end

    it "rolls back by moment, newest first" do
      versions = {
        20220907021800909_i64 => true,
           20220906195432_i64 => true,
           20220908000000_i64 => true,
      }

      plan = Micrate.migration_plan(versions, 20220908000000_i64, 20220906195432_i64, :backwards)

      expect(plan).to eq([20220908000000_i64, 20220907021800909_i64])
    end

    it "accepts a pending 14-digit version that names a moment after the applied 17-digit one" do
      versions = {20220907021800909_i64 => true, 20220908000000_i64 => false}

      plan = Micrate.migration_plan(versions, 20220907021800909_i64, 20220908000000_i64, :forward)

      expect(plan).to eq([20220908000000_i64])
    end

    it "refuses a pending 14-digit version that names a moment before the applied 17-digit one" do
      versions = {20220906195432_i64 => false, 20220907021800909_i64 => true}

      error = error_raised_by(Micrate::UnorderedMigrationsException) do
        Micrate.migration_plan(versions, 20220907021800909_i64, 20220907021800909_i64, :forward)
      end

      expect(error.versions).to eq([20220906195432_i64])
    end
  end

  describe ".previous_version" do
    it "finds the 17-digit version that names the moment before a 14-digit one" do
      list_of_versions = [20220907021800909_i64, 20220908000000_i64]

      expect(Micrate.previous_version(20220908000000_i64, list_of_versions)).to eq(20220907021800909_i64)
    end

    it "finds the 14-digit version that names the moment before a 17-digit one" do
      list_of_versions = [20220908000000_i64, 20220908000000001_i64]

      expect(Micrate.previous_version(20220908000000001_i64, list_of_versions)).to eq(20220908000000_i64)
    end
  end

  describe ".migrations_by_version" do
    context "at the boundary: a 14-digit and a 17-digit version" do
      it "reads both, ordered by moment" do
        with_a_temporary_project do |_runner, _database|
          write_named_migration("20220907021800909_create_test_3.sql")
          write_named_migration("20220906195432_test_table_1.sql")

          expect(Micrate.migrations_by_version.keys).to eq([20220906195432_i64, 20220907021800909_i64])
        end
      end
    end

    context "at the boundary: a 14-digit version and a 17-digit version naming the same moment" do
      it "raises DuplicateMigrationVersion naming both files" do
        with_a_temporary_project do |_runner, _database|
          write_named_migration("20220906195432_test_table_1.sql")
          write_named_migration("20220906195432000_create_test_3.sql")

          error = error_raised_by(Micrate::DuplicateMigrationVersion) { Micrate.migrations_by_version }

          expect(error.list_of_file_names).to eq(["20220906195432000_create_test_3.sql", "20220906195432_test_table_1.sql"])
          expect(error.message.to_s).to contain("20220906195432000_create_test_3.sql and 20220906195432_test_table_1.sql")
        end
      end
    end

    context "just past the boundary: the 17-digit version one millisecond later" do
      it "reads both, the 14-digit version first" do
        with_a_temporary_project do |_runner, _database|
          write_named_migration("20220906195432001_create_test_3.sql")
          write_named_migration("20220906195432_test_table_1.sql")

          expect(Micrate.migrations_by_version.keys).to eq([20220906195432_i64, 20220906195432001_i64])
        end
      end
    end

    context "just past the boundary: versions of 13, 15, 16 and 18 digits" do
      it "raises InvalidMigrationVersion naming the file" do
        ["2022090619543", "202209061954320", "2022090619543200", "202209061954320000"].each do |written_version|
          with_a_temporary_project do |_runner, _database|
            file_name = "#{written_version}_test_table_1.sql"
            write_named_migration(file_name)

            error = error_raised_by(Micrate::InvalidMigrationVersion) { Micrate.migrations_by_version }

            expect(error.written_version).to eq(written_version)
            expect(error.found_in).to eq(file_name)
            expect(error.message.to_s).to start_with("#{file_name} carries version \"#{written_version}\" (#{written_version.size} characters).")
          end
        end
      end
    end

    context "just past the boundary: 14 characters that are not all digits" do
      it "raises InvalidMigrationVersion naming the file" do
        with_a_temporary_project do |_runner, _database|
          write_named_migration("2022090619543a_test_table_1.sql")

          error = error_raised_by(Micrate::InvalidMigrationVersion) { Micrate.migrations_by_version }

          expect(error.found_in).to eq("2022090619543a_test_table_1.sql")
        end
      end
    end
  end

  describe "Migration.version_in_file_name" do
    context "just past the boundary: a minus sign before 13 digits" do
      it "raises InvalidMigrationVersion naming the file" do
        error = error_raised_by(Micrate::InvalidMigrationVersion) do
          Micrate::Migration.version_in_file_name("-2022090619543_test_table_1.sql")
        end

        expect(error.written_version).to eq("-2022090619543")
        expect(error.found_in).to eq("-2022090619543_test_table_1.sql")
      end
    end
  end

  describe "Migration.from_version" do
    it "finds the file with exactly that version, not a 17-digit file starting with the same digits" do
      with_a_temporary_project do |_runner, _database|
        write_named_migration("20220906195432123_create_test_3.sql")

        expect { Micrate::Migration.from_version(20220906195432_i64) }.to raise_error(Micrate::MigrationNotFound)
        expect(Micrate::Migration.from_version(20220906195432123_i64).name).to eq("20220906195432123_create_test_3.sql")
      end
    end
  end

  describe ".create" do
    it "writes a 14-digit version, the second the time names" do
      with_a_temporary_project do |_runner, _database|
        file_name = Micrate.create("add_authors", Micrate.migrations_dir, Time.utc(2026, 1, 2, 3, 4, 5, nanosecond: 999_000_000))

        expect(file_name).to eq(File.join("db", "migrations", "20260102030405_add_authors.sql"))
      end
    end
  end
end

Spectator.describe Micrate::Runner do
  describe "#up" do
    it "runs the issue's pair, the 14-digit file first because it names the earlier moment" do
      with_a_temporary_project do |runner, database|
        write_named_migration("20220906195432_test_table_1.sql", "CREATE TABLE test_table_1 (id INTEGER);")
        write_named_migration("20220907021800909_create_test_3.sql", "CREATE TABLE test_3 (id INTEGER);")

        runner.up(database)

        expect(list_of_recorded_versions(database)).to eq([20220906195432_i64, 20220907021800909_i64])
        expect(runner.dbversion(database)).to eq(20220907021800909_i64)
      end
    end

    it "runs a 14-digit file written after a 17-digit version already in the history table" do
      with_a_temporary_project do |runner, database|
        write_named_migration("20220907021800909_create_test_3.sql", "CREATE TABLE test_3 (id INTEGER);")
        runner.up(database)

        write_named_migration("20220908195432_test_table_1.sql", "CREATE TABLE test_table_1 (id INTEGER);")
        runner.up(database)

        expect(list_of_recorded_versions(database)).to eq([20220907021800909_i64, 20220908195432_i64])
        expect(runner.dbversion(database)).to eq(20220908195432_i64)
        expect(list_of_table_names(database)).to contain("test_table_1")
      end
    end
  end

  describe "#down and #redo" do
    it "rolls back from a 17-digit version to the 14-digit version applied before it" do
      with_a_temporary_project do |runner, database|
        write_named_migration("20220906195432_test_table_1.sql")
        write_named_migration("20220907021800909_create_test_3.sql")
        runner.up(database)

        runner.redo(database)
        expect(runner.dbversion(database)).to eq(20220907021800909_i64)

        runner.down(database)
        expect(runner.dbversion(database)).to eq(20220906195432_i64)
      end
    end

    it "redoes a 14-digit version applied after a 17-digit one, then rolls it back to the 17-digit version" do
      with_a_temporary_project do |runner, database|
        write_named_migration("20220907021800909_create_test_3.sql")
        write_named_migration("20220908195432_test_table_1.sql")
        runner.up(database)

        runner.redo(database)
        expect(runner.dbversion(database)).to eq(20220908195432_i64)
        expect(list_of_recorded_versions(database)).to eq([20220907021800909_i64, 20220908195432_i64, 20220908195432_i64])

        runner.down(database)

        expect(runner.dbversion(database)).to eq(20220907021800909_i64)
      end
    end
  end

  describe "#migration_status" do
    it "lists the migrations in the order of the moments they name" do
      with_a_temporary_project do |runner, database|
        write_named_migration("20220907021800909_create_test_3.sql")
        write_named_migration("20220906195432_test_table_1.sql")
        write_named_migration("20220908000000_test_table_2.sql")

        list_of_names = runner.migration_status(database).keys.map(&.name)

        expect(list_of_names).to eq(["20220906195432_test_table_1.sql", "20220907021800909_create_test_3.sql", "20220908000000_test_table_2.sql"])
      end
    end
  end
end
