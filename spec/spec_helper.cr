require "log"
require "file_utils"
require "spectator"
require "spectator/should"
require "sqlite3"
require "../src/micrate"

Log.setup(:error)

SQLITE_URL_OF_THE_TEMPORARY_PROJECT = "sqlite3:./application.sqlite3"

# Runs the block inside a new, empty project folder (with db/migrations) and
# yields a runner for a SQLite database in it and an open connection to it.
# These specs use a real database because the behavior under test is what a
# failure does to the schema and to the history table.
def with_a_temporary_project(&)
  project_directory = File.tempname("micrate_spec")
  Dir.mkdir_p(File.join(project_directory, "db", "migrations"))

  begin
    Dir.cd(project_directory) do
      runner = Micrate::Runner.new(SQLITE_URL_OF_THE_TEMPORARY_PROJECT)
      runner.connect do |database|
        yield runner, database
      end
    end
  ensure
    FileUtils.rm_rf(project_directory)
  end
end

def write_migration_file(version : Int64, source : String) : Nil
  File.write("db/migrations/#{version}_example.sql", source)
end

def write_migration(version : Int64, up_sql : String, down_sql : String = "SELECT 1;") : Nil
  write_migration_file(version, "-- +micrate Up\n#{up_sql}\n\n-- +micrate Down\n#{down_sql}\n")
end

def list_of_table_names(database) : Array(String)
  database.query_all("SELECT name FROM sqlite_master WHERE type = 'table' ORDER BY name", as: String)
end

# Runs the block and returns the error of the given class it raises, so a spec
# can check the error's fields. Fails when the block raises nothing.
def error_raised_by(error_class : T.class, &) : T forall T
  begin
    yield
  rescue error : T
    return error
  end

  raise "Expected #{T} to be raised, and nothing was"
end
