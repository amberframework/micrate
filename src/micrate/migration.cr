module Micrate
  class Migration
    SQL_CMD_PREFIX = "-- +micrate "

    getter version
    getter name
    getter source

    def initialize(@version : Int64, @name : String, @source : String)
    end

    # Algorithm ported from Goose
    #
    # Complex statements cannot be resolved by just splitting the script by semicolons.
    # In this cases we allow using StatementBegin and StatementEnd directives as hints.
    #
    # Raises `InvalidMigration` when the section for `direction` is missing,
    # holds no statement, or ends before its last statement does.
    def statements(direction)
      statements = [] of String
      section_name = direction == :forward ? "Up" : "Down"
      count_of_sections_for_direction = 0

      buffer = Micrate::StatementBuilder.new

      statement_ended = false
      ignore_semicolons = false
      direction_is_active = false
      buffer_holds_unfinished_sql = false

      source.split("\n").each do |line|
        if line.starts_with? SQL_CMD_PREFIX
          cmd = line[SQL_CMD_PREFIX.size..-1].strip
          case cmd
          when "Up", "Down"
            if direction_is_active && (buffer_holds_unfinished_sql || ignore_semicolons)
              raise_unfinished_statement(section_name)
            end
            direction_is_active = cmd == section_name
            count_of_sections_for_direction += 1 if direction_is_active
          when "StatementBegin"
            if direction_is_active
              ignore_semicolons = true
            end
          when "StatementEnd"
            if direction_is_active
              statement_ended = ignore_semicolons == true
              ignore_semicolons = false
            end
          else
            # TODO? invalid command
          end
        end

        next unless direction_is_active

        buffer.write(line + "\n")
        buffer_holds_unfinished_sql = true if has_sql?(line)

        if (!ignore_semicolons && ends_with_semicolon(line)) || statement_ended
          statement_ended = false
          buffer_holds_unfinished_sql = false
          statements.push buffer.to_s
          buffer.reset
        end
      end

      if direction_is_active && (buffer_holds_unfinished_sql || ignore_semicolons)
        raise_unfinished_statement(section_name)
      end

      if count_of_sections_for_direction == 0
        raise InvalidMigration.new(version, name, "has no '#{SQL_CMD_PREFIX}#{section_name}' section")
      end

      if statements.empty?
        raise InvalidMigration.new(version, name,
          "has no SQL statement in its #{section_name} section, so running it would change nothing. " \
          "Write the statement, or `SELECT 1;` for a step that is meant to do nothing")
      end

      statements
    end

    # Whether the line finishes a statement: its last character is a semicolon
    # once a trailing `--` comment is removed. A `--` inside a quoted string or
    # identifier is part of the SQL, not a comment.
    #
    # MySQL reads a backslash inside a string as an escape and PostgreSQL and
    # SQLite read it as an ordinary character. A migration does not know its
    # database, so the line counts as finished when either reading says so.
    def ends_with_semicolon(s)
      code_before_line_comment(s, backslash_escapes: false).rstrip.ends_with?(';') ||
        code_before_line_comment(s, backslash_escapes: true).rstrip.ends_with?(';')
    end

    private def has_sql?(line : String) : Bool
      !code_before_line_comment(line, backslash_escapes: false).blank?
    end

    private def code_before_line_comment(line : String, backslash_escapes : Bool) : String
      open_quote : Char? = nil
      previous_was_dash = false
      skip_this_character = false

      line.each_char_with_index do |character, index|
        if skip_this_character
          skip_this_character = false
          next
        end

        if open_quote
          if backslash_escapes && character == '\\'
            skip_this_character = true
          elsif character == open_quote
            open_quote = nil
          end
        elsif character == '\'' || character == '"' || character == '`'
          open_quote = character
          previous_was_dash = false
        elsif character == '-'
          return line[0, index - 1] if previous_was_dash
          previous_was_dash = true
        else
          previous_was_dash = false
        end
      end

      line
    end

    private def raise_unfinished_statement(section_name : String) : NoReturn
      raise InvalidMigration.new(version, name,
        "ends its #{section_name} section in the middle of a statement. " \
        "End the statement with a semicolon, or close '#{SQL_CMD_PREFIX}StatementBegin' with '#{SQL_CMD_PREFIX}StatementEnd'")
    end

    # Reads the migration in `file_name`, a file in `Micrate.migrations_dir`
    # whose name starts with its version and an underscore.
    #
    # Raises `InvalidMigrationVersion`, naming the file, when the version is not
    # a 14-digit or a 17-digit timestamp.
    def self.from_file(file_name : String)
      full_path = File.join(Micrate.migrations_dir, file_name)
      new(version_in_file_name(file_name), file_name, File.read(full_path))
    end

    # The version `file_name` starts with: everything before the first
    # underscore, which must be 14 or 17 digits (a minus sign or any other
    # character is refused). `Int64` matches the history table's signed
    # `BIGINT` column; see `Micrate.version_with_milliseconds`.
    def self.version_in_file_name(file_name : String) : Int64
      written_version = file_name.split("_", 2).first
      unless written_version.matches?(/\A[1-9]\d{13}(?:\d{3})?\z/)
        raise InvalidMigrationVersion.new(written_version, file_name)
      end

      written_version.to_i64
    end

    # The migration whose file name carries exactly `version`. A 14-digit
    # version does not find the 17-digit file that starts with the same digits.
    def self.from_version(version : Int64) : Migration
      prefix = "#{version}_"
      file_name = Dir.entries(Micrate.migrations_dir).find(&.starts_with?(prefix))
      raise MigrationNotFound.new(version) unless file_name

      self.from_file(file_name)
    end
  end
end
