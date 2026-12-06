module Micrate
  # :nodoc:
  # The value of the `version:` line in the text of a shard.yml, without the
  # quotes or the trailing comment YAML allows there.
  macro version_declared_in(shard_yml_text)
    {{ shard_yml_text.lines.find(&.starts_with?("version:")).gsub(/\Aversion:\s*/, "").gsub(/\s+#.*\z/, "").strip.gsub(/\A["']|["']\z/, "") }}
  end

  # Read from shard.yml when Micrate is compiled, so the two cannot disagree.
  VERSION = version_declared_in({{ read_file("#{__DIR__}/../../shard.yml") }})
end
