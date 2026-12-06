require "fileutils"
require "json"
require "minitest/autorun"
require "open3"
require "rbconfig"
require "tmpdir"

class CheckRailsStyleTest < Minitest::Test
  SCRIPT = File.expand_path("../check_rails_style.rb", __dir__)

  def setup
    @root = Dir.mktmpdir
    FileUtils.mkdir_p(File.join(@root, ".codex/hooks"))
    @hook = File.join(@root, ".codex/hooks/check_rails_style.rb")
    FileUtils.cp(SCRIPT, @hook)
    FileUtils.mkdir_p(File.join(@root, "bin"))
    git("init", "-q")
    File.write(File.join(@root, "existing.rb"), "original")
    File.write(File.join(@root, "deleted.rb"), "original")
    git("add", ".")
    git("-c", "user.name=Hook Test", "-c", "user.email=hook@example.test", "commit", "-qm", "Baseline")
  end

  def teardown
    FileUtils.remove_entry(@root)
  end

  def test_lints_changed_and_new_files_with_existing_project_commands
    File.write(File.join(@root, "existing.rb"), "updated")
    File.unlink(File.join(@root, "deleted.rb"))
    File.write(File.join(@root, "new file.rb"), "new")
    File.write(File.join(@root, "template.html.erb"), "new")
    git("add", "template.html.erb")
    install_linter("rubocop", 0)
    install_linter("npm", 0)

    assert_equal({}, run_hook)
    assert_equal [ "--force-exclusion", "--format", "simple", "./existing.rb", "./new file.rb" ],
      File.readlines(File.join(@root, "rubocop.log"), chomp: true)
    assert_equal [ "run", "herb:lint", "--", "--no-color", "--simple", "./template.html.erb" ],
      File.readlines(File.join(@root, "npm.log"), chomp: true)
  end

  def test_reports_both_linters_and_requests_one_correction_pass
    File.write(File.join(@root, "new.rb"), "new")
    File.write(File.join(@root, "template.html.erb"), "new")
    install_linter("rubocop", 1)
    install_linter("npm", 1)

    first = run_hook
    assert_equal "block", first["decision"]
    assert_includes first["reason"], "rubocop offense"
    assert_includes first["reason"], "npm offense"

    second = run_hook(active: true)
    assert_includes second.fetch("systemMessage"), "rubocop offense"
    assert_nil second["decision"]
  end

  def test_skips_linters_when_only_documentation_changes
    File.write(File.join(@root, "AGENTS.md"), "new")
    assert_equal({}, run_hook)
  end

  private

  def git(*arguments)
    output, status = Open3.capture2e("git", *arguments, chdir: @root)
    assert status.success?, output
  end

  def install_linter(name, exit_code)
    path = File.join(@root, "bin", name)
    File.write(path, "#!/bin/sh\nprintf '%s\\n' \"$@\" > #{name}.log\necho '#{name} offense'\nexit #{exit_code}\n")
    File.chmod(0o755, path)
  end

  def run_hook(active: false)
    path = [ File.join(@root, "bin"), ENV.fetch("PATH") ].join(File::PATH_SEPARATOR)
    payload = { hook_event_name: "Stop", cwd: @root, stop_hook_active: active }
    stdout, stderr, status = Open3.capture3({ "PATH" => path }, RbConfig.ruby, @hook, stdin_data: JSON.generate(payload))
    assert status.success?, stderr
    JSON.parse(stdout)
  end
end
