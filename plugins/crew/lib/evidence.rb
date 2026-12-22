require_relative 'run'

module Crew
  class Run
    def collect(id, model = nil, effort = nil, approval = nil)
      raise 'Wrong attempt' unless active && active['id'] == id
      raise 'Reconcile launch first' unless active['block']
      record_runtime(model == '?' ? nil : model, effort == '?' ? nil : effort, approval)
      step = active['step']
      report = Crew.read(File.join(active['out'], 'report.json'))
      %w[id candidate step].each { |key| raise "Stale #{key}" unless report.fetch(key) == active[key] }
      text(report, 'summary')
      outcome = report.fetch('outcome')
      guard unless queue.include?('approve')
      case outcome
      when 'BLOCKED'
        text(report, 'unblock')
        state['blocked'] = report
        queue.replace(['upgrade']) if mode == 'quick' || (mode == 'light' && report['needs_design'])
      when 'ISSUES'
        issues = array(report, 'findings')
        raise 'Missing findings' if issues.empty?
        issues.each { |f| validate_finding(f) }
        nits, issues = issues.partition { |f| f['severity'] == 'nit' }
        (state['nits'] ||= []).concat(nits)
        if issues.empty?
          raise 'Nits only apply to reviews' unless %w[review edge].include?(step)
          coverage(report)
          %w[spec standards].each { |axis| text(report, axis) }
          advance
          finish('report' => report)
          return
        end
        state['findings'].concat(issues)
        if mode == 'quick' || (mode == 'light' && report['needs_design'])
          queue.replace(['upgrade'])
        elsif issues.any? { |f| f['kind'] == 'scope' }
          queue.replace(['intake'])
        elsif queue.include?('approve')
          state['documents'].clear
          queue.replace(sequence)
        elsif %w[review edge].include?(step)
          advance
        else
          correct
        end
      when 'PASS'
        accept(step, report)
        state.delete('blocked')
      else raise 'Invalid outcome'
      end
      finish('report' => report)
    end

    def validate_finding(f)
      %w[axis severity location detail kind].each { |key| text(f, key) }
      raise 'Invalid severity' unless %w[nit minor major critical].include?(f['severity'])
      raise 'Invalid axis' unless %w[spec standards].include?(f['axis'])
      raise 'Invalid kind' unless %w[mechanical behavioral scope].include?(f['kind'])
    end

    def coverage(report)
      results = report.fetch('results')
      raise 'Missing criterion evidence' unless results.is_a?(Hash) && results.keys.sort == state['intake']['criteria'].sort
      results.keys.each { |key| text(results, key) }
    end

    def accept(step, report)
      text(report, 'guidance')
      case step
      when 'plan', 'research', 'debate', 'challenge', 'scenarios'
        coverage(report) if %w[plan scenarios].include?(step)
        if step == 'scenarios'
          scenarios = report.fetch('scenarios')
          raise 'Need cases for all criteria' unless scenarios.is_a?(Hash) && scenarios.keys.sort == state['intake']['criteria'].sort
          scenarios.each_value { |cmd| validate_command(cmd) }
        end
        state['documents'][step] = report
        Crew.write(document_path(report, step), text(report, 'document'))
        queue.shift
      when 'review', 'edge'
        coverage(report)
        %w[spec standards].each { |axis| text(report, axis) }
        raise 'Use ISSUES for findings' unless report.fetch('findings', []) == []
        advance
      else
        coverage(report) if %w[build test].include?(step)
        text(report, 'checks')
        text(report, 'deviations')
        freeze_patch(step, report)
      end
    end

    def freeze_patch(step, report)
      files = array(report, 'files')
      if files.empty?
        raise 'Missing implementation' unless step == 'test'
        text(report, 'no_changes')
        queue.shift
        return
      end
      dir = active['dir']
      raise 'Wrong worker revision' unless Crew.git(dir, 'rev-parse', 'HEAD') == state['candidate']
      files.each do |f|
        if step == 'test' && !state['intake']['test_paths'].any? { |glob| File.fnmatch?(glob, f, File::FNM_PATHNAME) }
          raise "Outside approved test scope: #{f}"
        end
        raise 'Unsafe file' unless f.is_a?(String) && !f.start_with?('/', '-', '.crew-') && (f.split('/') & %w[.git .. .]).empty?
      end
      Crew.git(dir, '--literal-pathspecs', 'add', '-A', '--', *files)
      changed = Crew.git(dir, 'diff', '--cached', '--name-only', '-z', '--no-renames').split("\0")
      raise 'Check exact changed files' unless changed.sort == files.sort
      patch = File.join(attempt_dir(active), 'candidate.patch')
      Crew.git(dir, 'diff', '--cached', '--binary', '--no-renames', "--output=#{patch}")
      state['pending'] = { 'patch' => patch, 'digest' => Digest::SHA256.file(patch).hexdigest,
                           'tree' => Crew.git(dir, 'write-tree'), 'step' => step, 'id' => active['id'] }
      queue.unshift('integrate')
    end

    SUBJECT = /\A(?:feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert)(?:\([a-z0-9]+(?:-[a-z0-9]+)*\))?!?: [a-z][^[:cntrl:]]*\z/

    def integrate(digest, subject = nil)
      check_guidance
      check_documents
      pending = state.fetch('pending')
      tree = state['tree']
      patch = pending['patch']
      raise 'Review current patch' unless digest == pending['digest'] && Digest::SHA256.file(patch).hexdigest == digest
      subject ||= pending['subject']
      unless subject && SUBJECT.match?(subject) && subject.length <= 50 &&
             subject == subject.strip && !subject.end_with?('.') && !subject.include?("\u2014")
        raise 'Use a Conventional Commit subject of at most 50 characters'
      end
      raise 'Commit subject changed during recovery' if pending['subject'] && pending['subject'] != subject
      pending['subject'] = subject
      guard unless pending['started']
      pending['started'] = true
      save('integration-started')
      raise 'Wrong branch' unless Crew.git(tree, 'branch', '--show-current') == state['branch']
      if Crew.git(tree, 'rev-parse', 'HEAD') == state['candidate']
        if Crew.git(tree, 'status', '--porcelain').empty?
          Crew.git(tree, 'apply', '--index', patch)
        end
        raise 'Unexpected staged content' unless Crew.git(tree, 'write-tree') == pending['tree']
        Crew.git(tree, 'diff', '--cached', '--check')
        Crew.git(tree, 'commit', '-m', subject)
      end
      raise 'Unexpected commit' unless Crew.git(tree, 'rev-parse', 'HEAD^') == state['candidate'] &&
                                       Crew.git(tree, 'rev-parse', 'HEAD^{tree}') == pending['tree']
      state['candidate'] = Crew.git(tree, 'rev-parse', 'HEAD')
      guard
      pending['commit'] = state['candidate']
      (state['commits'] ||= []) << state.delete('pending')
      state['verified'] = nil
      queue.shift(2)
    end

    def advance
      queue.shift
      correct if queue.first == 'close' && state['findings'].any?
    end

    def correct
      if state['round'] >= 2
        queue.replace(['escalate'])
        return
      end
      state['round'] += 1
      kinds = state['findings'].map { |f| f['kind'] }
      fixes = %w[behavioral mechanical] & kinds
      fixes.each { |step| state['skipped'].delete(step) }
      queue.replace(fixes + verification)
    end

    def verify(action, verdict)
      raise "Expected #{queue.first}" unless action == queue.first
      raise 'Lead must review diff and guidance' if verdict.strip.empty?
      guard
      if action == 'close'
        raise 'Unverified candidate' unless state['verified'] == state['candidate']
      end
      record = { 'candidate' => state['candidate'], 'stage' => action, 'review' => verdict, 'results' => [] }
      state['checks'] << record
      checks = state['intake']['checks'].map { |cmd| ['repository', cmd] }
      checks += state['documents'].fetch('scenarios', {}).fetch('scenarios', {}).to_a
      checks.each do |criterion, cmd|
        Dir.mktmpdir('check-', @root) do |tmp|
          dir = File.join(tmp, 'work')
          copy(dir)
          policy = @platform.sandbox([tmp], protected_paths + [File.join(dir, '.git')])
          out, status = Open3.capture2e({ 'TMPDIR' => tmp }, *policy, *cmd, chdir: dir)
          record['results'] << { 'criterion' => criterion, 'argv' => cmd, 'output' => out, 'pass' => status.success? }
          unless status.success?
            if mode == 'quick'
              queue.replace(['upgrade'])
            elsif action == 'verify'
              state['findings'] << { 'kind' => 'behavioral', 'axis' => 'spec', 'severity' => 'major',
                                     'location' => cmd.join(' '), 'detail' => out.empty? ? 'Check failed' : out }
              correct
            end
            save('check-failed')
            raise "Failed #{criterion}: #{out}"
          end
          save('check-passed')
        end
      end
      guard
      state['findings'] = []
      state['verified'] = state['candidate']
      state['closed'] = true if action == 'close'
      queue.shift
    end
  end
end
