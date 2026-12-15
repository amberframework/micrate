# frozen_string_literal: true

# Checks the workflow side of the macOS decision, which the shell test of
# scripts/ci_macos_decision.sh cannot see: the release triggers, the Decide
# step, and that every macOS job waits on the decision and reports through
# the macOS gate job.
#   ruby scripts/ci_macos_workflow_check.rb WORKFLOW...  # exits 1 on a failure
require "yaml"
require "open3"
require "tmpdir"

DECISION_JOB = "macos-decision"
RELEASE_EVENT = "github.event_name == 'workflow_dispatch' || startsWith(github.ref, 'refs/tags/') || " \
                "startsWith(github.ref, 'refs/heads/release/')"
# A macOS job runs when the decision says run, or when the decision job did not
# succeed on a release event. A failed decision never sends a pull request or a
# default-branch push to macOS.
JOB_CONDITION = "(needs.#{DECISION_JOB}.outputs.run == 'true' || " \
                "needs.#{DECISION_JOB}.result != 'success' && (#{RELEASE_EVENT}))"
# The whole `if:` every gated macOS job carries, compared as one string, so
# no extra clause can widen when macOS runs.
JOB_IF = "${{ !cancelled() && #{JOB_CONDITION} }}"
ACCEPTED_JOB_IF = {}.freeze
DECIDE_ENV = { "EVENT_NAME" => "${{ github.event_name }}", "REF" => "${{ github.ref }}" }.freeze

def load_workflow(path)
  YAML.safe_load(File.read(path), aliases: true)
end

# Evaluates JOB_CONDITION itself (GitHub's && binds tighter than ||, as Ruby's
# does) for one event, ref, decision result and decision output.
def job_condition_holds?(event, ref, result, run)
  expression = JOB_CONDITION
               .gsub("needs.#{DECISION_JOB}.outputs.run", run.inspect)
               .gsub("needs.#{DECISION_JOB}.result", result.inspect)
               .gsub("github.event_name", event.inspect)
               .gsub("github.ref", ref.inspect)
               .gsub(/startsWith\(("[^"]*"), '([^']*)'\)/) { "#{Regexp.last_match(1)}.start_with?('#{Regexp.last_match(2)}')" }
  eval(expression) # a fixed expression whose inputs are string literals
end

def job_if_accepted?(id, condition)
  condition.to_s.strip == ACCEPTED_JOB_IF.fetch(id, JOB_IF)
end

def decide_step(workflow, path)
  job = workflow.fetch("jobs").fetch(DECISION_JOB) { abort "#{path}: no #{DECISION_JOB} job" }
  job.fetch("steps").find { |step| step["id"] == "decide" } || abort("#{path}: no step with id decide")
end

workflows = ARGV
abort "usage: ci_macos_workflow_check.rb WORKFLOW..." if workflows.empty?

failures = []
ok = ->(name, condition) { condition ? puts("ok   #{name}") : (failures << name; puts("FAIL #{name}")) }

# The job condition per event: event, ref, decision result, decision output, runs macOS.
[["pull_request", "refs/pull/1/merge", "success", "false", false],
 ["pull_request", "refs/pull/1/merge", "failure", "", false],
 ["pull_request", "refs/pull/1/merge", "cancelled", "", false],
 ["push", "refs/heads/main", "failure", "", false],
 ["push", "refs/heads/master", "success", "false", false],
 ["schedule", "refs/heads/main", "failure", "", false],
 ["push", "refs/heads/release/1.0", "success", "false", false],
 ["pull_request", "refs/pull/1/merge", "success", "true", true],
 ["workflow_dispatch", "refs/heads/main", "success", "true", true],
 ["workflow_dispatch", "refs/heads/main", "failure", "", true],
 ["push", "refs/tags/v1.0.0", "failure", "", true],
 ["push", "refs/heads/release/1.0", "failure", "", true]].each do |event, ref, result, run, expected|
  got = job_condition_holds?(event, ref, result, run)
  ok.call("job condition: #{event} #{ref}, decision #{result} run=#{run.inspect} #{expected ? 'runs' : 'skips'} macOS",
          got == expected)
end

# The whole `if:` string: job, condition, accepted.
[["unlisted-job", JOB_IF, true],
 ["unlisted-job", "#{JOB_IF}\n", true],
 ["unlisted-job", "${{ !cancelled() && github.actor == 'x' || #{JOB_CONDITION} }}", false],
 ["unlisted-job", "${{ always() || !cancelled() && #{JOB_CONDITION} }}", false],
 ["unlisted-job", "${{ #{JOB_CONDITION} }}", false],
 ["unlisted-job", "", false]].each do |id, condition, expected|
  ok.call("job if: #{id} #{condition.strip.inspect} is #{expected ? 'accepted' : 'refused'}",
          job_if_accepted?(id, condition) == expected)
end

workflows.each do |path|
  workflow = load_workflow(path)
  jobs = workflow.fetch("jobs")
  triggers = workflow.fetch(true) { workflow.fetch("on") }

  ok.call("#{path}: push runs on release/** and tags", Array(triggers.dig("push", "branches")).include?("release/**") &&
                                                         !Array(triggers.dig("push", "tags")).empty?)
  ok.call("#{path}: workflow_dispatch is a trigger", triggers.key?("workflow_dispatch"))

  # The Decide step reads the event and the ref, and accepts only `run` or `skip`; anything else fails it.
  step = decide_step(workflow, path)
  ok.call("#{path}: Decide step passes EVENT_NAME and REF", step.fetch("env", {}) == DECIDE_ENV)
  { "skip" => "false", "run" => "true", "" => "(step failed)", "garbage" => "(step failed)",
    :crash => "(step failed)" }.each do |output, expected|
    Dir.mktmpdir do |dir|
      Dir.mkdir(File.join(dir, "scripts"))
      script = output == :crash ? "exit 3\n" : "printf '%s\\n' '#{output}'\n"
      File.write(File.join(dir, "scripts/ci_macos_decision.sh"), script)
      out = File.join(dir, "out")
      _, status = Open3.capture2e({ "GITHUB_OUTPUT" => out }, "bash", "-e", "-c", step.fetch("run"), chdir: dir)
      got = status.success? && File.exist?(out) ? File.read(out)[/^run=(\w+)$/, 1] : "(step failed)"
      ok.call("#{path}: decision output #{output.inspect} gives #{expected.start_with?("(") ? expected : "run=#{expected}"}", got == expected)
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
    ok.call("#{path}: #{id} runs when the decision says run, or fails on a release event",
            job_if_accepted?(id, job["if"]))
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
