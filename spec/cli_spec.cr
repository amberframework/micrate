require "./spec_helper"

Spectator.describe Micrate::Cli do
  # The process exit code itself is checked by scripts/exercise_cli.sh, which
  # runs the built command-line tool against every database. `Cli.run` turns
  # any error raised here into exit status 1.
  describe ".run_up" do
    it "raises when a SQL statement fails and stops before later migrations" do
      with_a_temporary_project do |_runner, database|
        write_migration(20260101000000, "CREATE TABLE authors (id INTEGER);")
        write_migration(20260102000000, "CREATE TABLE broken (((;")
        write_migration(20260103000000, "CREATE TABLE books (id INTEGER);")
        Micrate.connection_url = SQLITE_URL_OF_THE_TEMPORARY_PROJECT

        begin
          error = error_raised_by(Micrate::MigrationFailed) { Micrate::Cli.run_up }

          expect(error.migration_version).to eq(20260102000000)
          expect(list_of_table_names(database)).to contain("authors")
          expect(list_of_table_names(database)).not_to contain("books")
        ensure
          Micrate.connection_url = nil
        end
      end
    end
  end
end
