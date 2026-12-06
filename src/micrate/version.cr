module Micrate
  # Read from shard.yml when Micrate is compiled, so the two cannot disagree.
  VERSION = {{ read_file("#{__DIR__}/../../shard.yml").lines.find(&.starts_with?("version:")).gsub(/\Aversion:\s*/, "").strip }}
end
