require_relative 'platform'
require_relative 'artifacts'
require_relative 'operations'

module Crew
  class Run
    include Artifacts
    include Operations
    attr_reader :state

    def initialize(root, platform = Platform.new)
      @root = File.realpath(root)
      @platform = platform
      @file = path('state.json')
    end

    def path(*parts)
      File.join(@root, *parts)
    end

    def execute(action, *args)
      return wait_for_attempt(*args) if action == 'wait'
      File.open(path('lock'), action == 'status' ? 'r' : 'a') do |lock|
        raise 'Another lead owns this run' unless lock.flock(File::LOCK_EX | File::LOCK_NB)
        @state = File.exist?(@file) ? Crew.read(@file) : {}
        raise 'Run not initialized' if state.empty? && action != 'start'
        return status if action == 'status'
        if action == 'resume' && state['closed']
          return status.merge('configuration_changed' => Crew.settings != state['workers'])
        end
        @action = action
        before = Crew.digest(state) if action == 'reconcile'
        sync_journal
        if action == 'resume'
          check_guidance
          check_tree if state['created'] && !state.dig('pending', 'started')
          check_documents
          preflight(queue.select { |step| STEPS.key?(step) }.map { |step| role(step) })
          reconcile if active
          save
          return status.merge('configuration_changed' => Crew.settings != state['workers'])
        end
        if action == 'cleanup'
          @cleanup_id = args.first
          cleanup(*args)
          save
          return status
        end
        raise 'Run closed' if state['closed']
        raise 'Resolve active attempt first' if active && !%w[collect reconcile abandon].include?(action)
        case action
        when 'start' then start(*args)
        when 'approve' then approve(*args)
        when 'revise' then revise(*args)
        when 'dispatch' then dispatch(*args)
        when 'collect' then collect(*args)
        when 'reconcile' then reconcile(*args)
        when 'abandon' then abandon(*args)
        when 'integrate' then integrate(*args)
        when 'verify', 'close' then verify(action, *args)
        else raise "Unknown command #{action}"
        end
        save unless action == 'reconcile' && before == Crew.digest(state)
        status
      end
    end

    def status
      state.merge('run' => @root, 'next' => active ? 'reconcile or collect' : queue.first,
                  'revision' => revision)
    end

    def queue
      state['queue']
    end

    def active
      state['active']
    end

    def mode
      state['mode']
    end

    def role(step)
      return 'developer' if step == 'mechanical' && mode == 'light'
      STEPS.fetch(step)
    end

    def sequence
      steps = []
      steps << 'plan' if %w[normal thorough].include?(mode)
      steps += %w[challenge scenarios] if mode == 'thorough'
      steps << 'approve' unless mode == 'quick'
      steps + ['build'] + verification
    end

    def verification
      steps = []
      steps << 'test' if %w[normal thorough].include?(mode)
      steps << 'verify'
      steps << 'review' unless mode == 'quick'
      steps << 'edge' if mode == 'thorough'
      steps + ['close']
    end

    def start(repo, intake)
      raise 'Already initialized' unless state.empty?
      source = File.realpath(Crew.git(repo, 'rev-parse', '--show-toplevel'))
      raise 'Run must be outside repository' if @root == source || @root.start_with?(source + '/')
      base = Crew.git(source, 'rev-parse', 'HEAD')
      id = SecureRandom.hex(6)
      @state = { 'repo' => source, 'base' => base, 'candidate' => base, 'workers' => Crew.settings,
                 'branch' => "crew/#{id}", 'tree' => "#{source}-crew-#{id}", 'round' => 0,
                 'attempts' => [], 'history' => [], 'checks' => [] }
      revise(intake, 'initial intake')
    end

    def revise(intake, reason)
      raise 'Finish pending integration first' if state['pending']
      raise 'Escalated run requires a new run' if queue == ['escalate']
      raise 'Explain the change' if reason.strip.empty?
      data = Crew.read(intake)
      selected = data.fetch('mode')
      raise 'Invalid mode' unless MODES.include?(selected)
      %w[goal task].each { |k| text(data, k) }
      %w[constraints exclusions assumptions decisions guidance].each { |k| array(data, k) }
      %w[criteria checks].each { |k| raise "Missing #{k}" if array(data, k).empty? }
      data['criteria'].each { |c| raise 'Invalid criterion' unless c.is_a?(String) && !c.strip.empty? }
      data['checks'].each { |cmd| validate_command(cmd) }
      if selected == 'quick'
        raise 'Quick requires explicit request and permitted skip' unless data['explicit'] == true && data['skip_allowed'] == true
        raise 'Increase mode before continuing' if queue == ['upgrade'] || state['approval']
        text(data, 'skip_reason')
      end
      text(data, 'specification') if selected == 'thorough'
      if %w[normal thorough].include?(selected)
        array(data, 'test_paths').each do |pattern|
          raise 'Use scoped test paths' unless pattern.is_a?(String) && pattern.match?(/(test|spec|fixture|mock)/i)
        end
      end
      text(data, 'plan') if selected == 'light'
      if mode && mode != selected
        text(data, 'mode_approval')
        raise 'Higher mode required' if queue == ['upgrade'] && MODES.index(selected) <= MODES.index(mode)
      end
      raise 'Higher mode required' if queue == ['upgrade'] && selected == mode
      state.delete('blocked')
      state['history'] << state.slice('intake', 'approval', 'documents', 'queue', 'findings').merge('reason' => reason)
      state.update('mode' => selected, 'intake' => data, 'documents' => {}, 'approval' => nil,
                   'findings' => [], 'verified' => nil)
      state['queue'] = sequence
      state['required'] = sequence
      state['skipped'] = ((STEPS.keys + ['approve']) - sequence).to_h do |step|
        [step, selected == 'quick' ? data['skip_reason'] : "#{selected} mode, optional or unnecessary unless requested"]
      end
      preflight(sequence.select { |s| STEPS.key?(s) }.map { |s| role(s) })
    end

    def preflight(roles)
      roles.uniq.each do |name|
        instructions(name)
      rescue StandardError => e
        raise "#{name}: #{e.message}"
      end
      check_guidance
      @platform.check(state['workers'], roles)
    end

    def check_guidance
      state['intake']['guidance'].each do |rule|
        %w[source scope rules].each { |key| text(rule, key) }
        next unless rule['path'] && rule['required']
        raise "Recheck guidance #{rule['path']}" unless Digest::SHA256.file(rule['path']).hexdigest == rule['sha256']
      end
    end

    def instructions(name)
      body = File.read(File.join(ROOT, 'roles', "#{name}.md"))
      skills = body.match(/^Skills: (.+)$/)[1].split
      skills << 'principles:test-behavior' if mode == 'light' && name == 'developer'
      skills << 'practices:typescript' if state['intake']['typescript'] && %w[architect developer junior reviewer tester].include?(name)
      files = skills.map do |skill|
        plugin, short = skill.split(':')
        relative = "skills/#{short}/SKILL.md"
        override = state['intake'].fetch('skill_paths', {})[skill]
        options = [File.join(ROOT, '..', plugin, relative)]
        %w[.codex .claude].each do |config|
          options.concat(Dir.glob(File.join(Dir.home, config, 'plugins/cache/agents-vstack', plugin, '*', relative)))
        end
        override || options.find { |f| File.file?(f) } || raise("#{name}: missing #{skill}")
      end
      files += state['intake'].fetch('skills', {}).fetch(name, [])
      ([body] + files.map { |file| "Skill #{file}\n#{File.read(file)}" }).join("\n\n")
    end

    def revision
      Crew.digest([mode, state['intake'], state['documents']])
    end

    def approve(hash, consent)
      check_documents
      raise 'Current plan approval required' unless queue.first == 'approve' && hash == revision && !consent.strip.empty?
      state['approval'] = { 'revision' => hash, 'consent' => consent }
      queue.shift
    end

    def check_documents
      state['documents'].each do |step, report|
        file = document_path(report, step)
        raise 'Document changed, revise and reapprove' unless File.read(file) == report['document']
      end
    end

    def guard
      check_documents
      check_guidance
      if mode != 'quick' && state.dig('approval', 'revision') != revision
        raise 'Plan changed, renew approval'
      end
      tree = state['tree']
      unless state['created']
        raise "Occupied sibling #{tree}" if File.exist?(tree) || File.symlink?(tree)
        raise 'Unwritable parent' unless File.writable?(File.dirname(tree))
        Crew.git(state['repo'], 'worktree', 'add', '-b', state['branch'], tree, state['base'])
        state['created'] = true
        save('worktree-created')
      end
      check_tree
    end

    def check_tree
      tree = state['tree']
      raise 'Unexpected branch' unless Crew.git(tree, 'branch', '--show-current') == state['branch']
      raise 'Candidate changed' unless Crew.git(tree, 'rev-parse', 'HEAD') == state['candidate']
      raise 'Dirty worktree' unless Crew.git(tree, 'status', '--porcelain').empty?
    end

    def copy(dir)
      Crew.git(@root, 'clone', '--shared', '--no-checkout', state['repo'], dir)
      Crew.git(dir, 'checkout', '--detach', state['candidate'])
      Crew.git(dir, 'remote', 'remove', 'origin')
    end

    def protected_paths
      [state['repo'], state['tree'], File.expand_path(Crew.git(state['repo'], 'rev-parse', '--git-common-dir'), state['repo'])].select { |p| File.exist?(p) }
    end

    def dispatch(session, anchor, step = queue.first, question = '')
      if %w[research debate].include?(step) && step != queue.first
        raise 'Only during planning' unless %w[plan challenge scenarios approve].include?(queue.first) && mode != 'light' && !question.strip.empty?
        queue.unshift(step)
        state['skipped'].delete(step)
        state['required'] << step
      end
      raise "Expected #{queue.first}" unless step == queue.first && STEPS.key?(step)
      name = role(step)
      preflight([name])
      @platform.targets(session, anchor)
      guard unless queue.include?('approve')
      id = SecureRandom.hex(8)
      folder = Artifacts.reserve(@root, name)
      attempt = { 'folder' => File.basename(folder), 'id' => id, 'step' => step, 'role' => name, 'worker' => state['workers'][name],
                  'candidate' => state['candidate'], 'round' => state['round'], 'question' => question,
                  'session' => session, 'anchor' => anchor, 'label' => "crew-#{step}-#{id}",
                  'dir' => File.join(folder, 'work'), 'out' => File.join(folder, 'out'), 'tmp' => File.join(folder, 'tmp'),
                  'brief' => File.join(folder, 'brief.md'), 'writer' => %w[build test mechanical behavioral].include?(step) }
      copy(attempt['dir'])
      if attempt['writer'] && attempt['worker']['provider'] == 'codex'
        attempt['out'] = File.join(attempt['dir'], ".crew-#{id}")
      end
      %w[out tmp].each { |d| Dir.mkdir(attempt[d]) }
      diff = File.join(folder, 'changes.diff')
      Crew.git(state['repo'], 'diff', "--output=#{diff}", state['base'], state['candidate'])
      inputs = state.slice('intake', 'base', 'mode', 'documents', 'findings')
      inputs['findings'] = [] if step == 'edge'
      inputs['documents'] = inputs['documents'].reject { |k, _| k == 'scenarios' } unless step == 'test'
      brief = [instructions(name), File.read(File.join(ROOT, 'roles/report.md')),
               "Base diff: #{diff}", JSON.pretty_generate(attempt), JSON.pretty_generate(inputs)].join("\n\n")
      Crew.write(attempt['brief'], brief)
      state.delete('blocked')
      state['active'] = attempt
      save('launch-intent')
      attempt['block'] = @platform.launch(attempt, attempt['worker'], protected_paths)
      save('launched')
      reconcile
    end

    def reconcile(id = nil)
      raise 'Attempt changed' if id && id != active&.fetch('id')
      raise 'No active attempt' unless active
      matches = @platform.blocks(active['session'], active['label'])
      active['observed'] = matches
      active['report_present'] = File.file?(File.join(active['out'], 'report.json'))
      unless matches.size == 1
        save('ownership-uncertain')
        raise 'Ownership uncertain, inspect pane and artifacts'
      end
      block = matches.first.fetch('block_id')
      raise 'Block changed' if active['block'] && active['block'] != block
      active['block'] = block
      records = @platform.observe(active['session'], block)
      observations = active['observations'] ||= []
      if observations.last&.fetch('records') != records
        observations << { 'time' => Time.now.utc.iso8601, 'records' => records }
      end
    end

    def abandon(id, reason)
      raise 'Confirm stopped attempt and reason' unless active && active['id'] == id && !reason.strip.empty?
      raise 'Reconcile uncertain launch before abandoning' unless active['block'] || reason.start_with?('confirmed absent: ')
      present = @platform.inventory(active['session']).any? do |block|
        block['label'] == active['label'] || block['block_id'] == active['block']
      end
      raise 'Pane still exists' if present
      finish('abandoned' => reason)
    end

    def finish(result)
      if result['report']
        active['archive'] = File.join(attempt_dir(active), 'report.json')
        Crew.write(active['archive'], result['report'])
      end
      state['attempts'] << state.delete('active').merge(result)
    end

    def text(hash, key)
      value = hash.fetch(key)
      raise "Invalid #{key}" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def array(hash, key)
      value = hash.fetch(key)
      raise "Invalid #{key}" unless value.is_a?(Array)
      value
    end

    def validate_command(cmd)
      raise 'Use nonempty argv arrays' unless cmd.is_a?(Array) && !cmd.empty? && cmd.all? { |arg| arg.is_a?(String) && !arg.empty? }
    end
  end
end
