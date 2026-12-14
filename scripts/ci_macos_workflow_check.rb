# frozen_string_literal: true

# Checks the workflow side of the macOS decision, which the shell test of
# scripts/ci_macos_decision.sh cannot see.
#   ruby scripts/ci_macos_workflow_check.rb paths WORKFLOW...  # prints MACOS_PATHS (all must agree)
#   ruby scripts/ci_macos_workflow_check.rb check WORKFLOW...  # checks the wiring, exits 1 on a failure
require "yaml"
require "open3"
require "tmpdir"

DECISION_JOB = "macos-decision"
JOB_CONDITION = "needs.#{DECISION_JOB}.result != 'success' || needs.#{DECISION_JOB}.outputs.run == 'true'"

def load_workflow(path) = YAML.safe_load(File.read(path), aliases: true)

def decide_step(workflow, path)
  job = workflow.fetch("jobs").fetch(DECISION_JOB) { abort "#{path}: no #{DECISION_JOB} job" }
  job.fetch("steps").find { |step| step["id"] == "decide" } || abort("#{path}: no step with id decide")
end

def paths_of(path)
  decide_step(load_workflow(path), path).dig("env", "MACOS_PATHS").to_s.lines.map(&:strip).reject(&:empty?)
end

command, *workflows = ARGV
abort "usage: ci_macos_workflow_check.rb paths|check WORKFLOW..." if workflows.empty?
lists = workflows.map { |path| paths_of(path) }
abort "MACOS_PATHS differ between #{workflows.join(' and ')}" unless lists.uniq.size == 1
abort "MACOS_PATHS is empty in #{workflows.first}" if lists.first.empty?
if command == "paths"
  puts lists.first
  exit 0
end
abort "usage: ci_macos_workflow_check.rb paths|check WORKFLOW..." unless command == "check"

failures = []
ok = ->(name, condition) { condition ? puts("ok   #{name}") : (failures << name; puts("FAIL #{name}")) }

workflows.each do |path|
  workflow = load_workflow(path)
  jobs = workflow.fetch("jobs")
  triggers = workflow.fetch(true) { workflow.fetch("on") }

  ok.call("#{path}: push runs on release/** and tags", Array(triggers.dig("push", "branches")).include?("release/**") &&
                                                         !Array(triggers.dig("push", "tags")).empty?)
  ok.call("#{path}: workflow_dispatch is a trigger", triggers.key?("workflow_dispatch"))

  # The Decide step: only an exact `skip` skips; anything else runs.
  step = decide_step(workflow, path)
  { "skip" => "false", "run" => "true", "" => "true", "garbage" => "true", :crash => "true" }.each do |output, expected|
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, "scripts"))
      script = output == :crash ? "exit 3\n" : "printf '%s\\n' '#{output}'\n"
      File.write(File.join(dir, "scripts/ci_macos_decision.sh"), script)
      out = File.join(dir, "out")
      _, status = Open3.capture2e({ "GITHUB_OUTPUT" => out }, "bash", "-e", "-c", step.fetch("run"), chdir: dir)
      got = status.success? && File.exist?(out) ? File.read(out)[/^run=(\w+)$/, 1] : "(step failed)"
      ok.call("#{path}: decision output #{output.inspect} gives run=#{expected}", got == expected)
    end
  end

  gated = jobs.select { |id, job| id != DECISION_JOB && Array(job["needs"]).include?(DECISION_JOB) }
  gate_id, gate = gated.find { |_, job| job["name"] == "macOS" }
  ok.call("#{path}: has a gate job named macOS", gate)
  next unless gate

  macos_jobs = gated.reject { |id, _| id == gate_id }
  ok.call("#{path}: at least one macOS job is gated", !macos_jobs.empty?)
  macos_jobs.each do |id, job|
    ok.call("#{path}: #{id} runs on macOS", [job["runs-on"], job["strategy"]].to_s.match?(/macos/i))
    ok.call("#{path}: #{id} runs when the decision says run or fails", job["if"].to_s.include?(JOB_CONDITION))
  end
  ok.call("#{path}: gate runs always", gate["if"].to_s.include?("always()"))
  ok.call("#{path}: gate needs every gated job", (macos_jobs.keys + [DECISION_JOB]).all? { |id| Array(gate["needs"]).include?(id) })
  jobs.each do |id, job|
    next if id == gate_id || job.fetch("steps", []).empty?
    runs_macos = [job["runs-on"], job["strategy"]].to_s.match?(/macos/i)
    ok.call("#{path}: macOS job #{id} is gated", !runs_macos || macos_jobs.key?(id)) if runs_macos
  end
  gate_step = gate.fetch("steps").find { |s| s.dig("env", "RESULTS") == "${{ join(needs.*.result, ' ') }}" }
  next puts("note #{path}: the gate lists its results itself; its script is not exercised here") unless gate_step

  { "success skipped" => true, "success success" => true, "skipped skipped" => true,
    "success failure" => false, "success cancelled" => false, "failure skipped" => false }.each do |results, pass|
    _, status = Open3.capture2e({ "RESULTS" => results }, "bash", "-e", "-c", gate_step.fetch("run"))
    ok.call("#{path}: gate with #{results.inspect} #{pass ? 'passes' : 'fails'}", status.success? == pass)
  end
end
abort "#{failures.size} workflow check(s) failed" unless failures.empty?
puts "workflow checks pass"
