require "fileutils"
require "json"
require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"

class EnforceMigrationGeneratorTest < Minitest::Test
  SCRIPT = File.expand_path("../enforce_migration_generator.rb", __dir__)
  ROOT = File.expand_path("../../..", __dir__)
  EXISTING_MIGRATION = Dir.glob("db/migrate/*.rb", base: ROOT).first
  NEW_MIGRATION = "db/migrate/29990101000000_rails_hook_probe.rb"

  def test_manual_patch_creation_is_blocked_in_each_rails_directory
    {
      NEW_MIGRATION => "generate migration",
      "app/models/admin/rails_hook_probe.rb" => "generate model",
      "app/controllers/admin/rails_hook_probe_controller.rb" => "generate controller",
      "app/views/shared/_rails_hook_probe.html.erb" => "generate erb:controller"
    }.each do |path, generator|
      assert_includes denial("apply_patch", "*** Begin Patch\n*** Add File: #{path}\n+example\n*** End Patch"), generator
    end
  end

  def test_patch_updates_and_unrelated_new_files_are_allowed
    assert_nil denial("apply_patch", "*** Update File: #{EXISTING_MIGRATION}\n@@\n+example")
    assert_nil denial("apply_patch", "*** Add File: test/rails_hook_probe.rb\n+example")
  end

  def test_patch_move_into_a_new_migration_is_blocked
    assert denial("apply_patch", "*** Update File: README.md\n*** Move to: #{NEW_MIGRATION}")
  end

  def test_direct_shell_writes_are_blocked
    [
      "touch '#{NEW_MIGRATION}'",
      "cat >\"#{NEW_MIGRATION}\" <<'RUBY'\n# migration\nRUBY",
      "printf text | tee -a app/models/rails_hook_probe.rb",
      "cp README.md app/views/shared/_rails_hook_probe.html.erb",
      "mv README.md app/controllers/rails_hook_probe_controller.rb",
      "ruby -e 'File.write(\"#{NEW_MIGRATION}\", \"\")'",
      "python3 -c 'from pathlib import Path; Path(\"#{NEW_MIGRATION}\").write_text(\"\")'",
      "cd db/migrate && touch #{File.basename(NEW_MIGRATION)}",
      "touch #{File.join(ROOT, NEW_MIGRATION)}"
    ].each do |command|
      assert denial("Bash", command), command
    end
  end

  def test_shell_paths_are_relative_to_the_tool_working_directory
    assert denial("Bash", "touch #{File.basename(NEW_MIGRATION)}", cwd: File.join(ROOT, "db/migrate"))
    Dir.mktmpdir do |directory|
      assert_nil denial("Bash", "touch #{NEW_MIGRATION}", cwd: directory)
    end
  end

  def test_generators_are_allowed_but_do_not_exempt_chained_writes
    assert_nil denial("Bash", "bin/rails generate migration AddProbe")
    assert_nil denial("Bash", "bundle exec rails g model Probe name:string")
    assert_nil denial("Bash", "bin/rails generate controller Probes index")
    assert_nil denial("Bash", "bin/rails generate erb:controller shared _probe")
    assert_nil denial("Bash", "bin/rails generate scaffold Probe name:string > /tmp/rails-generator.log")
    assert denial("Bash", "bin/rails g migration AddProbe && touch #{NEW_MIGRATION}")
  end

  def test_reads_and_writes_to_existing_files_are_allowed
    assert_nil denial("Bash", "cat #{EXISTING_MIGRATION}; git diff -- db/migrate")
    assert_nil denial("Bash", "rg --files app/views | head")
    assert_nil denial("Bash", "printf '%s\\n' 'touch #{NEW_MIGRATION}'")
    assert_nil denial("Bash", "printf '\\n' >> #{EXISTING_MIGRATION}")
    assert_nil denial("Bash", "ruby -e 'File.read(\"#{EXISTING_MIGRATION}\")'")
    assert_nil denial("Bash", "sed -i 's/old/new/' #{EXISTING_MIGRATION}")
  end

  private

  def denial(tool, command, cwd: ROOT)
    payload = { hook_event_name: "PreToolUse", cwd: cwd, tool_name: tool, tool_input: { command: command } }
    stdout, stderr, status = Open3.capture3(RbConfig.ruby, SCRIPT, stdin_data: JSON.generate(payload))
    assert status.success?, stderr
    JSON.parse(stdout).dig("hookSpecificOutput", "permissionDecisionReason") unless stdout.empty?
  end
end
