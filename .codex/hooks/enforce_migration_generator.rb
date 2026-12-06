#!/usr/bin/env ruby

require "json"
require "shellwords"

ROOT = File.expand_path("../..", __dir__)
GENERATORS = {
  %r{\Adb/migrate/.+\.rb\z} => "bin/rails generate migration NAME",
  %r{\Aapp/models/.+\.rb\z} => "bin/rails generate model NAME",
  %r{\Aapp/controllers/.+\.rb\z} => "bin/rails generate controller NAME",
  %r{\Aapp/views/.+\z} => "bin/rails generate erb:controller NAME ACTION"
}.freeze

SHELL_SEPARATOR = /\A(?:[;&|]+|\n)\z/
SHELL_REDIRECT = /\A(?:>>?|>\||&>>?|<+)\z/
SHELL_TOKEN = /&>>?|>\||>>?|<+|[;&|]+|\n|\#[^\n]*|(?:'[^']*'|"(?:\\.|[^"\\])*"|\\[^\n]|[^\s'";&|<>\\])+/m
INLINE_WRITERS = [
  /\b(?:File|IO)\.(?:write|binwrite)\(\s*(['"])(.*?)\1/,
  /\b(?:File\.)?open\(\s*(['"])(.*?)\1\s*,\s*['"][wax]/,
  /\bPath\(\s*(['"])(.*?)\1\s*\)\.(?:write_text|write_bytes|touch)\b/,
  /\b(?:writeFile|appendFile|createWriteStream)(?:Sync)?\(\s*(['"])(.*?)\1/
].freeze

def new_file(path, cwd)
  absolute = File.expand_path(path, cwd)
  return unless absolute.start_with?("#{ROOT}/") && !File.exist?(absolute)

  relative = absolute.delete_prefix("#{ROOT}/")
  generator = GENERATORS.find { |pattern, _| pattern.match?(relative) }&.last
  [ relative, generator ] if generator
end

def patch_creation(patch, cwd)
  patch.each_line do |line|
    path = line[/\A\*\*\* (?:Add File|Move to): (.+)/, 1]
    if path && (creation = new_file(path.chomp, cwd))
      return creation
    end
  end
  nil
end

def command_destinations(words, cwd)
  return [] if words.empty?

  executable = File.basename(words.first)
  arguments = words.drop(1)
  operands = arguments.reject { |word| word.start_with?("-") }
  case executable
  when "touch", "tee"
    operands
  when "cp", "mv", "install", "ln"
    destination = operands.last
    return [] if operands.size < 2
    return [ destination ] unless File.directory?(File.expand_path(destination, cwd))

    operands[0...-1].map { |source| File.join(destination, File.basename(source)) }
  when "dd"
    arguments.filter_map { |word| word.delete_prefix("of=") if word.start_with?("of=") }
  when /\A(?:ruby|python[\d.]*|node)\z/
    inline_flag = arguments.index { |word| %w[-e -c --eval].include?(word) }
    return [] unless inline_flag && arguments[inline_flag + 1]

    INLINE_WRITERS.flat_map { |writer| arguments[inline_flag + 1].scan(writer).map(&:last) }
  else
    []
  end
end

def shell_creation(command, cwd)
  # shortcut: inspect literal shell destinations. Use filesystem policy if arbitrary subprocess writes must be controlled.
  tokens = command.gsub(/\\\n/, "").scan(SHELL_TOKEN)
  tokens.chunk { |token| SHELL_SEPARATOR.match?(token) }.each do |separator, segment|
    next if separator

    words = []
    destinations = []
    segment = segment.each
    loop do
      token = segment.next
      break if token.start_with?("#")

      if SHELL_REDIRECT.match?(token)
        target = segment.next
        destinations.concat(Shellwords.split(target)) if token.include?(">")
      else
        words.concat(Shellwords.split(token))
      end
    end

    words.shift while words.first&.match?(/\A[A-Za-z_]\w*=/)
    words.shift if words.first == "command"
    destinations.concat(command_destinations(words, cwd))
    destinations.each do |path|
      creation = new_file(path, cwd)
      return creation if creation
    end

    if words.first == "cd" && words.length == 2
      directory = File.expand_path(words.last, cwd)
      cwd = directory if File.directory?(directory)
    end
  end
  nil
end

event = JSON.parse($stdin.read)
command = event.dig("tool_input", "command")
exit unless command.is_a?(String)

cwd = event.fetch("cwd", ROOT)
creation = case event["tool_name"]
when "Bash" then shell_creation(command, cwd)
when "apply_patch" then patch_creation(command, cwd)
end
exit unless creation

path, generator = creation
puts JSON.generate(
  hookSpecificOutput: {
    hookEventName: "PreToolUse",
    permissionDecision: "deny",
    permissionDecisionReason: "Create #{path} with a Rails generator. Run `#{generator}`, then edit the generated file."
  }
)
