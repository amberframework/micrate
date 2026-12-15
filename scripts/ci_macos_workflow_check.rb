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
# The whole `if:` a gated macOS job carries, compared as one string, so no
# extra clause can widen when macOS runs.
JOB_IF = "${{ !cancelled() && #{JOB_CONDITION} }}"
# Jobs that also wait on earlier jobs' success, keyed by workflow file name and
# job id, each with those earlier jobs in the order the `if:` names them. Such a
# job's `if:` must be exactly JOB_IF with `needs.<job>.result == 'success' && `
# for each, so changing, dropping or adding a clause in the workflow fails the
# check, and so does an entry whose job no longer exists in a workflow this
# check reads, or whose listed jobs are missing from that job's `needs:`.
ACCEPTED_PREREQUISITES = {}.freeze
DECIDE_ENV = { "EVENT_NAME" => "${{ github.event_name }}", "REF" => "${{ github.ref }}" }.freeze

def load_workflow(path)
  YAML.safe_load(File.read(path), aliases: true)
end

# Evaluates a job's whole `if:` (GitHub's && binds tighter than ||, as Ruby's
# does) for one event, ref, decision result and output, and the results of the
# other jobs it names, in a run that was not cancelled.
def job_if_holds?(job_if, event, ref, result, run, needs = {})
  expression = job_if.strip.delete_prefix("${{").delete_suffix("}}")
                     .gsub("cancelled()", "false")
                     .gsub("needs.#{DECISION_JOB}.outputs.run", run.inspect)
                     .gsub("needs.#{DECISION_JOB}.result", result.inspect)
                     .gsub(/needs\.([\w-]+)\.result/) { needs.fetch(Regexp.last_match(1)).inspect }
                     .gsub("github.event_name", event.inspect)
                     .gsub("github.ref", ref.inspect)
                     .gsub(/startsWith\(("[^"]*"), '([^']*)'\)/) { "#{Regexp.last_match(1)}.start_with?('#{Regexp.last_match(2)}')" }
  eval(expression) # a fixed expression whose inputs are string literals
end

def job_condition_holds?(event, ref, result, run)
  job_if_holds?("${{ #{JOB_CONDITION} }}", event, ref, result, run)
end

def accepted_job_if(file, id, prerequisites = ACCEPTED_PREREQUISITES)
  clauses = prerequisites.fetch([file, id], []).map { |job| "needs.#{job}.result == 'success' && " }.join
  "${{ !cancelled() && #{clauses}#{JOB_CONDITION} }}"
end

def job_if_accepted?(file, id, condition, prerequisites = ACCEPTED_PREREQUISITES)
  condition.to_s.strip == accepted_job_if(file, id, prerequisites)
end

# The jobs an entry lists that the gated job's `needs:` (a list or one name)
# leaves out.
def missing_needs(listed, needs)
  listed - Array(needs)
end

# One failure name per stale entry: an entry for a workflow the check does not
# read, or one naming no gated macOS job in its workflow.
def stale_entry_failures(table, checked_files, seen_entries)
  table.keys.map do |file, id|
    if !checked_files.include?(file)
      "accepted entry #{file} #{id} names a workflow this check reads"
    elsif !seen_entries.include?([file, id])
      "accepted entry #{file} #{id} names a gated macOS job in #{file}"
    end
  end.compact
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

# The whole `if:` string: workflow file, job, condition, accepted.
[["ci.yml", "unlisted-job", JOB_IF, true],
 ["ci.yml", "unlisted-job", "#{JOB_IF}\n", true],
 ["ci.yml", "unlisted-job", "${{ !cancelled() && github.actor == 'x' || #{JOB_CONDITION} }}", false],
 ["ci.yml", "unlisted-job", "${{ always() || !cancelled() && #{JOB_CONDITION} }}", false],
 ["ci.yml", "unlisted-job", "${{ #{JOB_CONDITION} }}", false],
 ["ci.yml", "unlisted-job", "", false]].each do |file, id, condition, expected|
  ok.call("job if: #{file} #{id} #{condition.strip.inspect} is #{expected ? 'accepted' : 'refused'}",
          job_if_accepted?(file, id, condition) == expected)
end

# Each listed job, and a sample entry so the rules are exercised in a repository
# that lists none: its exact `if:` is accepted only for that workflow file and
# job; dropping, reordering or widening a clause is refused; and it runs macOS
# exactly when JOB_CONDITION does with every listed job successful, and never
# when one of them failed or was skipped.
sample = { ["sample.yml", "sample-macos"] => %w[build test] }.freeze
event_cases = [["pull_request", "refs/pull/1/merge", "success", "false"],
               ["pull_request", "refs/pull/1/merge", "success", "true"],
               ["pull_request", "refs/pull/1/merge", "failure", ""],
               ["push", "refs/heads/main", "success", "false"],
               ["workflow_dispatch", "refs/heads/main", "success", "true"],
               ["workflow_dispatch", "refs/heads/main", "failure", ""],
               ["push", "refs/tags/v1.0.0", "failure", ""],
               ["push", "refs/heads/release/1.0", "failure", ""]]
[ACCEPTED_PREREQUISITES, sample].each do |table|
  table.each do |(file, id), listed|
    entry = accepted_job_if(file, id, table)
    name = "accepted entry #{file} #{id} (#{listed.join(', ')})"
    ok.call("#{name}: its exact if: is accepted", job_if_accepted?(file, id, entry, table))
    ok.call("#{name}: its exact if: with surrounding whitespace is accepted", job_if_accepted?(file, id, " #{entry}\n", table))
    ok.call("#{name}: an empty if: is refused", !job_if_accepted?(file, id, "", table))
    ok.call("#{name}: refused for the same job in another workflow", !job_if_accepted?("other.yml", id, entry, table))
    ok.call("#{name}: refused for another job in its workflow", !job_if_accepted?(file, "#{id}-other", entry, table))
    ok.call("#{name}: plain JOB_IF is refused", !job_if_accepted?(file, id, JOB_IF, table))
    listed.each do |job|
      dropped = entry.sub("needs.#{job}.result == 'success' && ", "")
      ok.call("#{name}: refused without #{job}", !job_if_accepted?(file, id, dropped, table))
    end
    if listed.size > 1
      reordered = accepted_job_if(file, id, { [file, id] => listed.reverse })
      ok.call("#{name}: refused with its clauses reordered", !job_if_accepted?(file, id, reordered, table))
    end
    widened = entry.sub("!cancelled() && ", "!cancelled() && github.actor == 'x' || ")
    ok.call("#{name}: refused with a widening clause", !job_if_accepted?(file, id, widened, table))
    all_success = listed.to_h { |job| [job, "success"] }
    event_cases.each do |event, ref, result, run|
      expected = job_condition_holds?(event, ref, result, run)
      ok.call("#{name}: #{event} #{ref} decision #{result} run=#{run.inspect} with #{listed.join(', ')} successful " \
              "#{expected ? 'runs' : 'skips'} macOS", job_if_holds?(entry, event, ref, result, run, all_success) == expected)
      listed.each do |job|
        %w[failure skipped].each do |other|
          held = job_if_holds?(entry, event, ref, result, run, all_success.merge(job => other))
          ok.call("#{name}: #{event} #{ref} decision #{result} run=#{run.inspect} with #{job} #{other} skips macOS", !held)
        end
      end
    end
  end
end

# The two stale-entry refusals and the needs: refusal, on fixtures.
fixture = { ["ci.yml", "kept-macos"] => %w[test], ["ci.yml", "gone-macos"] => %w[test],
            ["gone.yml", "old-macos"] => %w[test] }
ok.call("stale entries: a missing job and an unread workflow each fail, by name",
        stale_entry_failures(fixture, ["ci.yml"], [["ci.yml", "kept-macos"]]) ==
          ["accepted entry ci.yml gone-macos names a gated macOS job in ci.yml",
           "accepted entry gone.yml old-macos names a workflow this check reads"])
ok.call("stale entries: none when every entry's job is seen in a checked workflow",
        stale_entry_failures(fixture.first(1).to_h, ["ci.yml"], [["ci.yml", "kept-macos"]]).empty?)
ok.call("needs: every listed job present gives nothing missing",
        missing_needs(%w[test test-macos], %w[macos-decision test test-macos]).empty?)
ok.call("needs: one listed job left out is named",
        missing_needs(%w[test test-macos], %w[macos-decision test]) == ["test-macos"])
ok.call("needs: a one-name needs: is read as a list", missing_needs(%w[test], "test").empty?)
ok.call("needs: an absent needs: misses every listed job", missing_needs(%w[test], nil) == ["test"])

seen_entries = []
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
    seen_entries << [File.basename(path), id]
    listed = ACCEPTED_PREREQUISITES.fetch([File.basename(path), id], [])
    unless listed.empty?
      ok.call("#{path}: #{id} needs every job its accepted entry lists (#{listed.join(', ')})",
              missing_needs(listed, job["needs"]).empty?)
    end
    ok.call("#{path}: #{id} runs when the decision says run, or fails on a release event",
            job_if_accepted?(File.basename(path), id, job["if"]))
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
checked_files = workflows.map { |path| File.basename(path) }
# Every workflow that runs the decision is checked, so an entry for any other
# file (deleted, renamed, or one that gates no macOS job) is stale.
stale_entry_failures(ACCEPTED_PREREQUISITES, checked_files, seen_entries).each { |name| ok.call(name, false) }
abort "#{failures.size} workflow check(s) failed" unless failures.empty?
puts "workflow checks pass"
