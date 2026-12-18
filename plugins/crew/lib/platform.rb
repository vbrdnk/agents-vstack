require_relative 'settings'

module Crew
  class Platform
    def check(workers, roles)
      @executables = {}
      # Rex --shell=none skips the lead's shell setup. Keep absolute tooling
      # directories only, so a worker checkout cannot shadow a provider.
      dirs = ENV.fetch('PATH').split(File::PATH_SEPARATOR).select { |dir| dir.start_with?('/') }.uniq
      @tool_path = dirs.join(File::PATH_SEPARATOR)
      Crew.command('git', '--version')
      help = Crew.command('rex', 'run', '--help')
      %w[--shell --focus --label --json --session --block].each { |flag| raise "Rex missing #{flag}" unless help.include?(flag) }
      Crew.command(*sandbox([], []), '/usr/bin/true')
      roles.uniq.group_by { |role| workers.fetch(role)['provider'] }.each do |provider, group|
        begin
          executable = dirs.map { |dir| File.join(dir, provider) }.find do |file|
            File.file?(file) && File.executable?(file)
          end
          raise 'executable missing from absolute PATH entries' unless executable
          help = Crew.command(executable, '--help')
          flags = provider == 'codex' ? %w[--model --sandbox --add-dir --config] : %w[--model --effort --add-dir --disallowedTools]
          home = File.join(Dir.home, ".#{provider}")
          raise "Initialize #{provider} first" unless File.directory?(home)
          auth = provider == 'codex' ? %w[login status] : %w[auth status]
          _, _, status = Open3.capture3(executable, *auth)
          raise 'sign in before dispatch' unless status.success?
          flags.each { |flag| raise "missing #{flag}" unless help.include?(flag) }
          @executables[provider] = executable
        rescue StandardError => e
          raise "#{provider} (#{group.join(', ')}): #{e.message}"
        end
      end
    end

    # The outer macOS policy follows children even when the CLI grants a tool permission.
    # Only the lead uses Git. Workers receive the base diff as an input file.
    def sandbox(writable, protected_paths)
      paths = lambda do |list|
        list.uniq.map { |path| "(subpath #{File.realpath(path).to_json})" }.join(' ')
      end
      policy = <<~PROFILE
        (version 1)
        (allow default)
        (deny file-write*)
        (allow file-write* (literal "/dev/null") (regex #"^/dev/tty") #{paths.call(writable)})
        (deny file-write* (regex #"/\\.git(/|$)") #{paths.call(protected_paths)})
        (deny process-exec (regex #"/(git|git-[^/]+|gh|glab|rex)$"))
      PROFILE
      ['/usr/bin/sandbox-exec', '-p', policy]
    end

    def targets(session, anchor)
      raise 'Use full Rex IDs' unless session.to_s.match?(/\Asession:[a-zA-Z0-9-]+\z/) &&
                                      anchor.to_s.match?(/\Ablock:[a-zA-Z0-9-]+\z/)
      raise 'Anchor not in session' unless inventory(session).any? { |b| b['block_id'] == anchor }
      [session, anchor]
    end

    def inventory(session)
      JSON.parse(Crew.command('rex', 'block', 'ls', '-s', session, '--json')).fetch('blocks')
    end

    def blocks(session, label)
      inventory(session).select { |block| block['label'] == label }
    end

    def observe(session, block)
      JSON.parse(Crew.command('rex', 'block', 'call', '-s', session, '-b', block, 'program_status')).fetch('records')
    rescue StandardError => e
      [{ 'unavailable' => e.message }]
    end

    def codex_policy
      ['-c', 'sandbox_workspace_write.network_access=false',
       '-c', 'sandbox_workspace_write.exclude_tmpdir_env_var=true',
       '-c', 'sandbox_workspace_write.exclude_slash_tmp=true',
       '-c', 'sandbox_workspace_write.writable_roots=[]']
    end

    def argv(worker, output, prompt, executable: worker.fetch('provider'))
      provider, model, effort = worker.fetch_values('provider', 'model', 'effort')
      args = [executable]
      args += ['--model', model] unless model == 'default'
      args += if provider == 'codex'
                codex_policy + ['--sandbox', 'workspace-write', '-a', 'never', '-c', "model_reasoning_effort=#{effort.to_json}"]
              else
                ['--effort', effort, '--add-dir', output, '--disallowedTools', 'Agent']
              end
      args + ['--', prompt]
    end

    def launch(attempt, worker, protected_paths)
      dir, out, session, anchor, label = attempt.fetch_values('dir', 'out', 'session', 'anchor', 'label')
      home = File.join(Dir.home, ".#{worker['provider']}")
      raise "Initialize #{worker['provider']} first" unless File.directory?(home)
      writable = [out, home, attempt['tmp']]
      writable << dir if attempt['writer']
      prompt = "Read #{attempt['brief']} and follow its instructions. Write only the assigned outputs."
      provider = worker.fetch('provider')
      executable = @executables&.fetch(provider, nil)
      raise "Run preflight for #{provider} before launch" unless executable
      command = argv(worker, out, prompt, executable: executable)
      env = ['/usr/bin/env', "PATH=#{@tool_path}"]
      if provider == 'codex'
        # macOS cannot nest Seatbelt policies. Keep Codex's own sandbox enabled.
        cwd = attempt['writer'] ? dir : out
        cmd = env + ["TMPDIR=#{out}/"] + command
      else
        cwd = dir
        cmd = sandbox(writable, protected_paths + [File.join(dir, '.git')]) +
              env + ["TMPDIR=#{attempt['tmp']}/", "CLAUDE_CODE_TMPDIR=#{attempt['tmp']}"] + command
      end
      targets(session, anchor)
      result = Crew.command('rex', 'run', '-s', session, '--label', label,
                            '--focus=false', '--shell=none', '-c', cwd, '--json', '--', *cmd)
      JSON.parse(result).fetch('block_ids').fetch(0)
    end
  end
end
