# Manual CLI smoke probe. No task, model request or trust confirmation.
require 'pty'
require 'io/console'
require_relative '../lib/platform'

$stdout.sync = true
platform = Crew::Platform.new
Dir.mktmpdir('crew-smoke-', __dir__) do |dir|
  %w[developer reviewer].each do |role|
    worker = Crew.settings[role]
    cli = worker['provider']
    home = File.expand_path("~/.#{cli}")
    args = platform.argv(worker, dir, '')[0...-2]
    args = platform.sandbox([home, dir], []) + args if cli == 'claude'
    PTY.spawn({ 'TERM' => 'xterm-256color', 'TMPDIR' => dir + '/' }, *args, chdir: dir) do |read, write, pid|
      read.winsize = [36, 120]
      buffer = ''.b
      deadline = Time.now + 4
      begin
        while Time.now < deadline
          next unless IO.select([read], nil, nil, 0.2)
          chunk = read.readpartial(8192)
          write.write("\e[1;1R") if chunk.include?("\e[6n")
          buffer << chunk
        end
      rescue EOFError, Errno::EIO
        puts "#{cli} exited"
      ensure
        read.close
        write.close
        Process.detach(pid) rescue nil
      end
      puts "#{cli}: #{buffer.gsub(/\e\[[0-9;?]*[a-zA-Z]/, '').gsub(/[^[:print:]]/, ' ').squeeze(' ')[0,650]}"
      puts "OSC 7501 observed: #{buffer.include?("\e]7501")}"
    end
  end
end
