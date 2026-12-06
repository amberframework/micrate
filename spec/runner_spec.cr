require "./spec_helper"

# Runs the block with DATABASE_URL set to `value` (or unset for nil) and no
# URL set in code, then restores both.
private def with_database_url(value : String?, &)
  saved_env = ENV["DATABASE_URL"]?
  Micrate.connection_url = nil
  if value
    ENV["DATABASE_URL"] = value
  else
    ENV.delete("DATABASE_URL")
  end
  begin
    yield
  ensure
    Micrate.connection_url = nil
    if saved_env
      ENV["DATABASE_URL"] = saved_env
    else
      ENV.delete("DATABASE_URL")
    end
  end
end

Spectator.describe Micrate::Runner do
  describe "connection URL" do
    it "reads DATABASE_URL when used, so an app may set it after requiring micrate" do
      with_database_url("postgres://localhost/set_late") do
        expect(Micrate.connection_url).to eq("postgres://localhost/set_late")
        expect(Micrate::DB.connection_url).to eq("postgres://localhost/set_late")
        expect(Micrate.default_runner.connection_url).to eq("postgres://localhost/set_late")
      end
    end

    it "prefers a URL set in code over DATABASE_URL" do
      with_database_url("postgres://localhost/from_env") do
        Micrate::DB.connection_url = "mysql://localhost/from_code"
        expect(Micrate.default_runner.connection_url).to eq("mysql://localhost/from_code")
      end
    end

    it "raises a clear error when no URL is configured" do
      with_database_url(nil) do
        expect { Micrate.default_runner }.to raise_error(Exception, /No database connection URL is configured/)
      end
    end
  end

  describe "dialect" do
    it "picks the dialect from the URL scheme" do
      expect(Micrate::Runner.new("postgresql://localhost/app").dialect).to be_a(Micrate::DB::Postgres)
      expect(Micrate::Runner.new("postgres://localhost/app").dialect).to be_a(Micrate::DB::Postgres)
      expect(Micrate::Runner.new("mysql://localhost/app").dialect).to be_a(Micrate::DB::Mysql)
      expect(Micrate::Runner.new("sqlite3:./app.db").dialect).to be_a(Micrate::DB::Sqlite3)
    end

    it "keeps each runner's dialect separate" do
      postgres = Micrate::Runner.new("postgres://localhost/one")
      mysql = Micrate::Runner.new("mysql://localhost/two")
      expect(postgres.dialect).to be_a(Micrate::DB::Postgres)
      expect(mysql.dialect).to be_a(Micrate::DB::Mysql)
    end

    it "raises for an unknown scheme" do
      expect { Micrate::Runner.new("oracle://localhost/app") }.to raise_error(Exception, /Could not infer SQL dialect/)
    end
  end
end

Spectator.describe Micrate::Runner do
  describe "#up" do
    context "when a migration fails" do
      it "raises with the driver's error as the cause" do
        with_a_temporary_project do |runner, database|
          write_migration(20260101000000, "CREATE TABLE broken (((;")

          error = error_raised_by(Micrate::MigrationFailed) { runner.up(database) }

          expect(error.migration_version).to eq(20260101000000)
          expect(error.migration_name).to eq("20260101000000_example.sql")
          expect(error.cause).to be_a(SQLite3::Exception)
        end
      end

      it "leaves the database at the last good version" do
        with_a_temporary_project do |runner, database|
          write_migration(20260101000000, "CREATE TABLE authors (id INTEGER);")
          write_migration(20260102000000, "CREATE TABLE broken (((;")

          error_raised_by(Micrate::MigrationFailed) { runner.up(database) }

          expect(runner.dbversion(database)).to eq(20260101000000)
        end
      end

      it "rolls back the failed migration's earlier statements and writes no history row for it" do
        with_a_temporary_project do |runner, database|
          write_migration(20260101000000, "CREATE TABLE authors (id INTEGER);\nCREATE TABLE broken (((;")

          error_raised_by(Micrate::MigrationFailed) { runner.up(database) }

          expect(list_of_table_names(database)).not_to contain("authors")
          expect(runner.dbversion(database)).to eq(0)
        end
      end
    end

    context "when a migration file cannot be run" do
      it "raises before any migration runs or any history is written" do
        with_a_temporary_project do |runner, database|
          write_migration(20260101000000, "CREATE TABLE authors (id INTEGER);")
          write_migration(20260102000000, "CREATE TABLE books (id INTEGER)")

          error = error_raised_by(Micrate::InvalidMigration) { runner.up(database) }

          expect(error.migration_version).to eq(20260102000000)
          expect(list_of_table_names(database)).not_to contain("authors")
          expect(runner.dbversion(database)).to eq(0)
        end
      end
    end

    context "when a statement holds two dashes inside a string" do
      it "runs the statement" do
        with_a_temporary_project do |runner, database|
          write_migration(20260101000000, "CREATE TABLE settings (value TEXT);\nINSERT INTO settings VALUES ('a--b');")

          runner.up(database)

          expect(database.query_all("SELECT value FROM settings", as: String)).to eq(["a--b"])
        end
      end
    end
  end

  describe "#redo" do
    context "when the migration's Up section can no longer be run" do
      it "raises before rolling back, so the migration stays applied" do
        with_a_temporary_project do |runner, database|
          write_migration(20260101000000, "CREATE TABLE authors (id INTEGER);", "DROP TABLE authors;")
          runner.up(database)
          write_migration(20260101000000, "CREATE TABLE authors (id INTEGER)", "DROP TABLE authors;")

          error_raised_by(Micrate::InvalidMigration) { runner.redo(database) }

          expect(list_of_table_names(database)).to contain("authors")
          expect(runner.dbversion(database)).to eq(20260101000000)
        end
      end
    end

    context "when the migration's Down section fails" do
      it "raises and leaves the migration applied" do
        with_a_temporary_project do |runner, database|
          write_migration(20260101000000, "CREATE TABLE authors (id INTEGER);", "DROP TABLE no_such_table;")
          runner.up(database)

          error_raised_by(Micrate::MigrationFailed) { runner.redo(database) }

          expect(runner.dbversion(database)).to eq(20260101000000)
        end
      end
    end
  end
end

Spectator.describe Micrate::Cli do
  describe ".extract_schema_name" do
    it "returns the server URL and the database name without changing the configured URL" do
      with_database_url("postgres://user:pass@localhost:5432/app_dev") do
        root_url, name = Micrate::Cli.extract_schema_name("postgres://user:pass@localhost:5432/app_dev")
        expect(root_url).to eq("postgres://user:pass@localhost:5432/postgres")
        expect(name).to eq("app_dev")
        expect(Micrate.connection_url).to eq("postgres://user:pass@localhost:5432/app_dev")
      end
    end
  end
end
