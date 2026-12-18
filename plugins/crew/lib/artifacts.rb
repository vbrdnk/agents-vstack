require 'time'
require_relative 'settings'

module Crew
  module Artifacts
    def self.reserve(parent, name)
      1.step do |n|
        folder = File.join(parent, n == 1 ? name : "#{name}-#{n}")
        begin
          Dir.mkdir(folder, 0700)
          return folder
        rescue Errno::EEXIST
          next
        end
      end
    end

    def self.create(repo, intake, home = Dir.home)
      source = File.realpath(Crew.git(repo, 'rev-parse', '--show-toplevel'))
      data = Crew.read(intake)
      slug = data.fetch('slug', data.fetch('goal')).downcase.scan(/[a-z0-9]+/).join('-')[0, 64].sub(/-+\z/, '')
      base = File.join(File.realpath(home), 'crew')
      parent = File.join(base, File.basename(source))
      [base, parent].each do |dir|
        raise 'Unsafe run directory' if File.symlink?(dir) || dir == source || dir.start_with?(source + '/')
        FileUtils.mkdir_p(dir, mode: 0700)
      end
      reserve(parent, slug.empty? ? 'task' : slug)
    end

    def attempt_dir(attempt)
      path(attempt.fetch('folder', attempt.fetch('id')))
    end

    def document_path(report, step)
      attempt = ([active] + state['attempts']).compact.find { |a| a['id'] == report['id'] }
      File.join(attempt_dir(attempt), "#{step}.md")
    end

    # The snapshot carries the last event so a crash between writes can be repaired.
    def sync_journal
      last = state['last_event']
      return unless last
      File.open(path('events.jsonl'), File::RDWR | File::CREAT | File::NOFOLLOW, 0600) do |file|
        pos = 0
        previous = nil
        file.each_line do |line|
          break unless line.end_with?("\n")
          previous = line
          pos += line.bytesize
        end
        return if previous && JSON.parse(previous)['seq'] == last['seq']
        file.truncate(pos)
        file.seek(pos)
        file.puts(JSON.generate(last))
        file.fsync
      end
    end

    def save(event = nil)
      attempt = case @action
                when 'cleanup' then state['attempts'].find { |a| a['id'] == @cleanup_id }
                when 'collect', 'abandon', 'integrate' then active || state['attempts'].last
                else active
                end
      entry = { 'seq' => state.dig('last_event', 'seq').to_i + 1, 'time' => Time.now.utc.iso8601(6),
                'action' => event || @action, 'next' => queue.first, 'candidate' => state['candidate'] }
      entry.merge!(attempt.slice('id', 'folder', 'role', 'step', 'block', 'runtime')) if attempt
      entry['outcome'] = attempt.dig('report', 'outcome') if @action == 'collect' && !active
      if active && active['observations']
        entry['signal'] = active['observations'].last['records'].map { |r| r['state'] }.compact
      end
      entry['subject'] = state['commits'].last['subject'] if entry['action'] == 'integrate'
      state['last_event'] = entry
      Crew.write(@file, state)
      sync_journal
      write_summary
    end

    def write_summary
      lines = ["# #{state['intake']['goal']}", '', "Mode: #{mode}", "Branch: #{state['branch']}",
               "Candidate: #{state['candidate']}", "Next: #{status['next'] || 'closed'}", '',
               '## Attempts', '']
      (state['attempts'] + [active].compact).each do |a|
        folder = File.basename(attempt_dir(a))
        outcome = a.dig('report', 'outcome') || (a['abandoned'] ? 'abandoned' : 'active')
        row = "- [#{folder}](#{folder}/brief.md) (#{a['step']}) #{outcome}"
        row += " [Report](#{folder}/report.json)" if a['archive']
        lines << row
        lines << "  - Requested #{a['worker'].values_at('provider', 'model', 'effort').join(' ')}"
        if a['runtime']
          runtime = a['runtime']
          lines << "  - Observed #{runtime['model'] || 'unknown'} at #{runtime['effort'] || 'unknown'} effort"
          lines << "  - Approval: #{runtime['approval']}" if runtime['approval']
        end
        lines << "  - #{a.dig('report', 'summary') || a['abandoned']}" if a['report'] || a['abandoned']
      end
      Array(state['commits']).each do |commit|
        lines << "- #{commit['commit'][0, 8]} #{commit['subject']}"
      end
      lines += ['', '## Checks', '']
      state['checks'].each do |check|
        check['results'].each do |r|
          lines << "- #{check['stage']} #{check['candidate'][0, 8]} #{r['criterion']} #{r['pass'] ? 'PASS' : 'FAIL'}"
        end
      end
      lines << "\n[State](state.json) | [Event history](events.jsonl)"
      Crew.write(path('README.md'), lines.join("\n") + "\n")
    end
  end
end
