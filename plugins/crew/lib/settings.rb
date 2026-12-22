require 'json'
require 'yaml'
require 'open3'
require 'digest'
require 'fileutils'
require 'securerandom'
require 'tmpdir'

module Crew
  ROOT = File.expand_path('..', __dir__)
  MODES = %w[quick light normal thorough].freeze
  ROLES = %w[architect researcher developer junior tester reviewer debater].freeze
  STEPS = {
    'plan' => 'architect', 'research' => 'researcher', 'debate' => 'debater',
    'challenge' => 'debater', 'scenarios' => 'tester', 'build' => 'developer',
    'behavioral' => 'developer', 'mechanical' => 'junior', 'test' => 'tester',
    'review' => 'reviewer', 'edge' => 'reviewer'
  }.freeze

  def self.parse(raw)
    task = raw.strip
    mode = nil
    while task.match?(/\A--mode(?:\s|=|$)/)
      match = task.match(/\A--mode(?:\s+|=)(\S+)(?:\s+|$)/)
      value = match && match[1]
      raise "Choose --mode #{MODES.join(', ')}" unless MODES.include?(value)
      raise 'Conflicting mode flags' if mode && mode != value
      mode = value
      task = match.post_match
    end
    inferred = task[/\A(?:please\s+)?(?:use|run in)\s+(quick|light|normal|thorough)\s+mode\b/i, 1]
    { 'mode' => mode || inferred&.downcase || 'normal', 'task' => task }
  end

  def self.settings(home = Dir.home)
    layers = [File.join(ROOT, 'crew.yaml')] +
             %w[crew.yaml crew.local.yaml].map { |f| File.join(home, '.config/crew', f) }
    result = {}
    layers.each_with_index do |path, index|
      next if index > 0 && !File.exist?(path)
      begin
        data = YAML.safe_load(File.read(path))
        raise 'expected workers mapping' unless data.is_a?(Hash) && data.keys == ['workers'] && data['workers'].is_a?(Hash)
        data['workers'].each do |role, patch|
          raise "unknown role #{role}" unless ROLES.include?(role)
          raise "#{role}: expected provider/model/effort mapping" unless patch.is_a?(Hash) && (patch.keys - %w[provider model effort]).empty?
          old = result.fetch(role, {})
          old = {} if patch.key?('provider') && patch['provider'] != old['provider']
          row = old.merge(patch)
          allowed = { 'claude' => %w[low medium high xhigh max], 'codex' => %w[minimal low medium high xhigh] }
          raise "#{role}: invalid provider" unless allowed.key?(row['provider'])
          raise "#{role}: missing or invalid model" unless row['model'].is_a?(String) && row['model'].match?(/\A[^\s-]\S*\z/)
          raise "#{role}: missing or invalid effort" unless allowed[row['provider']].include?(row['effort'])
          result[role] = row
        end
      rescue StandardError => e
        raise "#{path}: #{e.message}"
      end
    end
    result
  end

  def self.command(*args, dir: Dir.pwd)
    out, err, status = Open3.capture3(*args, chdir: dir)
    raise "#{args.first}: #{err} #{out}" unless status.success?
    out.strip
  end

  def self.git(dir, *args)
    command('git', '-C', dir, *args)
  end

  def self.write(path, data)
    tmp = "#{path}.#{SecureRandom.hex(8)}"
    File.open(tmp, 'wx', 0600) do |file|
      file.write(data.is_a?(String) ? data : JSON.pretty_generate(data))
      file.flush
      file.fsync
    end
    File.rename(tmp, path)
  end

  def self.read(path)
    raise "Missing or unsafe file #{path}" unless File.file?(path) && !File.symlink?(path)
    JSON.parse(File.read(path))
  end

  def self.digest(value)
    Digest::SHA256.hexdigest(JSON.generate(value))
  end
end
