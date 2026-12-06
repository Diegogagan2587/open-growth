#!/usr/bin/env ruby

require "json"
require "open3"
require "shellwords"

ROOT = File.expand_path("../..", __dir__)

def changed_paths(*arguments)
  output, status = Open3.capture2e("git", *arguments, chdir: ROOT)
  raise "Could not find changed files: #{output}" unless status.success?

  output.split("\0")
end

def check(command, paths)
  return if paths.empty?

  invocation = command + paths.map { |path| "./#{path}" }
  output, status = Open3.capture2e(*invocation, chdir: ROOT)
  return if status.success?

  "#{Shellwords.join(command)} failed.\n#{output.byteslice(0, 4_000).scrub}"
rescue Errno::ENOENT => error
  "Could not run #{command.first}. Install the project's Ruby and Node dependencies and rerun the check.\n#{error.message}"
end

event = JSON.parse($stdin.read)
tracked = changed_paths("diff", "--name-only", "-z", "HEAD", "--")
untracked = changed_paths("ls-files", "--others", "--exclude-standard", "-z")
files = (tracked | untracked).sort.select { |path| File.file?(File.join(ROOT, path)) }

ruby_files = files.select do |path|
  path.end_with?(".rb", ".rake", ".gemspec", ".ru") ||
    %w[Gemfile Rakefile].include?(File.basename(path)) ||
    (path.start_with?("bin/") && File.open(File.join(ROOT, path), &:gets)&.match?(/\A#!.*\bruby\b/))
end
template_files = files.select { |path| path.end_with?(".erb", ".html", ".rhtml") }

failures = [
  check(%w[bin/rubocop --force-exclusion --format simple], ruby_files),
  check(%w[npm run herb:lint -- --no-color --simple], template_files)
].compact

if failures.empty?
  puts "{}"
else
  reason = "Rails lint checks found issues in the working tree. Fix offenses in the files changed for this task and rerun the applicable checks.\n\n#{failures.join("\n\n")}"
  puts JSON.generate(event["stop_hook_active"] ? { systemMessage: reason } : { decision: "block", reason: reason })
end
