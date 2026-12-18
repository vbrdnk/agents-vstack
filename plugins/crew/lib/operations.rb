module Crew
  module Operations
    # Wait between snapshots without holding the run lock. A signal only
    # prompts the lead to inspect evidence, never to advance the queue.
    def wait_for_attempt(id, seconds = '30')
      duration = Integer(seconds)
      raise 'Wait must be 0 to 120 seconds' unless (0..120).cover?(duration)
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + duration
      loop do
        snapshot = execute('reconcile', id)
        current = snapshot['active']
        records = current.fetch('observations').last['records']
        signal = records.find { |r| r['state'] == 'blocked' } ||
                 records.find { |r| %w[done error].include?(r['state']) }
        result = { 'id' => id, 'records' => records }
        return result.merge('reason' => 'report') if current['report_present']
        return result.merge('reason' => signal['state']) if signal
        left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
        return result.merge('reason' => 'timeout') if left <= 0
        sleep [2, left].min
      end
    end

    def record_runtime(model, effort, approval)
      requested = active.fetch('worker')
      values = { 'model' => model, 'effort' => effort }
      values.each { |key, value| text(values, key) if value }
      changed = values.any? do |key, value|
        next false unless value && requested[key] != 'default' && requested[key] != value
        # An alias may expand to a versioned model name in the CLI banner.
        alias_match = key == 'model' && requested['provider'] == 'claude' &&
                      %w[opus sonnet haiku].include?(requested[key]) &&
                      value.downcase.match?(/\A(?:claude[ -])?#{requested[key]}(?:[ .-]\d+)*\z/)
        !alias_match
      end
      if changed && approval.to_s.strip.empty?
        raise 'Observed settings differ. Supply user approval before collection.'
      end
      active['runtime'] = values.merge('approval' => approval)
    end

    def cleanup(id)
      raise 'Close the run before cleanup' unless state['closed'] && !active
      attempt = state['attempts'].find { |a| a['id'] == id }
      raise 'No archived attempt' unless attempt && attempt['archive']
      return if attempt['cleaned']
      name = attempt.fetch('folder')
      role = attempt.fetch('role')
      raise 'Unexpected role folder' unless ROLES.include?(role) && name.match?(/\A#{role}(?:-\d+)?\z/)
      folder = attempt_dir(attempt)
      dir = File.join(folder, 'work')
      tmp = File.join(folder, 'tmp')
      raise 'Unsafe checkout' unless dir == attempt['dir'] && File.realpath(dir) == dir &&
                                    File.realpath(File.join(dir, '.git')) == File.join(dir, '.git')
      raise 'Report changed' unless Crew.read(File.join(folder, 'report.json')) == attempt['report']
      present = @platform.inventory(attempt['session']).any? do |b|
        b['block_id'] == attempt['block'] || b['label'] == attempt['label']
      end
      raise 'Close the worker first' if present
      raise 'Unexpected worker HEAD' unless Crew.git(dir, 'rev-parse', 'HEAD') == attempt['candidate']
      commit = Array(state['commits']).find { |c| c['id'] == id }
      expected = commit ? commit.fetch('tree') : Crew.git(dir, 'rev-parse', 'HEAD^{tree}')
      raise 'Staged files changed' unless Crew.git(dir, 'write-tree') == expected
      Crew.git(dir, 'diff', '--quiet', '--')
      extra = Crew.git(dir, 'ls-files', '--others', '-z').split("\0")
      local = ".crew-#{id}/report.json"
      if extra.include?(local)
        raise 'Worker report changed' unless Crew.read(File.join(dir, local)) == attempt['report']
        extra.delete(local)
      end
      raise 'Unexpected worker files' unless extra.empty?
      raise 'Unsafe scratch path' unless File.realpath(tmp) == tmp
      FileUtils.remove_entry_secure(dir)
      Dir.rmdir(tmp) if Dir.empty?(tmp)
      attempt['cleaned'] = true
    end
  end
end
