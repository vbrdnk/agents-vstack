require_relative 'lib/evidence'

begin
  File.umask(0077)
  action = ARGV.shift
  result = case action
           when 'parse' then Crew.parse(STDIN.read)
           when 'doctor'
             settings = Crew.settings
             platform = Crew::Platform.new
             session, anchor = ARGV.shift(2)
             platform.check(settings, ARGV.empty? ? Crew::ROLES : ARGV)
             { 'rex' => platform.targets(session, anchor), 'workers' => settings }
           when 'start'
             repo, intake = ARGV
             root = File.expand_path('~/.local/state/crew')
             FileUtils.mkdir_p(root)
             run = Dir.mktmpdir('run-', root)
             Crew::Run.new(run).execute(action, repo, intake)
           else Crew::Run.new(ARGV.shift).execute(action, *ARGV)
           end
  puts JSON.pretty_generate(result)
rescue StandardError => e
  warn "Crew: #{e.message}"
  exit 1
end
