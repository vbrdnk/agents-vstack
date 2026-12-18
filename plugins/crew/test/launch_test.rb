require 'minitest/autorun'
require_relative '../lib/platform'

class LaunchTest < Minitest::Test
  def executable(path, body)
    File.write(path, "#!/bin/sh\nset -eu\n#{body}\n")
    File.chmod(0700, path)
  end

  def test_bare_rex_path
    previous = ENV.to_h.slice('PATH', 'HOME')
    Dir.mktmpdir('launch-', __dir__) do |root|
      bin = File.join(root, 'tool bin')
      tools = File.join(root, 'project tools')
      [bin, tools, "#{root}/.claude", "#{root}/.codex"].each { |dir| Dir.mkdir(dir) }
      executable("#{tools}/crew-tool", 'echo ready')
      %w[codex claude].each do |name|
        executable("#{bin}/#{name}", <<~'SH')
          case "$1" in
            --help) echo "--model --sandbox --add-dir --config --effort --disallowedTools" ;;
            auth|login) echo "$0" > "$HOME/checked-${0##*/}" ;;
            *) printf '%s\n' "$0" > "$HOME/launched"; crew-tool >> "$HOME/launched" ;;
          esac
        SH
      end
      executable("#{bin}/rex", <<~'SH')
        case "$2" in
          --help) echo "--shell --focus --label --json --session --block" ;;
          ls) echo '{"blocks":[{"block_id":"block:anchor"}]}' ;;
          *)
            while [ "$1" != -- ]; do shift; done
            shift
            printf '%s\n' "$@" > "$HOME/args"
            PATH=/usr/bin:/bin "$@"
            echo '{"block_ids":["block:worker"]}'
            ;;
        esac
      SH
      ENV['HOME'] = root
      ENV['PATH'] = "#{bin}:#{tools}:/usr/bin:/bin"
      platform = Crew::Platform.new
      workers = Crew.settings(root)
      attempt = { 'dir' => root, 'out' => root, 'tmp' => root, 'session' => 'session:test',
                  'anchor' => 'block:anchor', 'label' => 'crew', 'brief' => 'brief.md' }
      platform.stub(:sandbox, []) do
        platform.check(workers, %w[developer reviewer])
        %w[developer reviewer].each do |role|
          worker = workers.fetch(role)
          assert_equal 'block:worker', platform.launch(attempt, worker, [])
          checked = File.read("#{root}/checked-#{worker['provider']}").strip
          assert_equal ["#{bin}/#{worker['provider']}", 'ready'], File.readlines("#{root}/launched", chomp: true)
          if role == 'reviewer'
            assert_includes File.readlines("#{root}/args", chomp: true), "CLAUDE_CODE_TMPDIR=#{root}"
          end
          assert_includes File.readlines("#{root}/args", chomp: true), checked
        end
      end
    end
  ensure
    ENV.update(previous)
  end
end
