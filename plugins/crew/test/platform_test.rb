require 'minitest/autorun'
require_relative '../lib/platform'

class PlatformTest < Minitest::Test
  def test_provider_flags
    platform = Crew::Platform.new
    config = Dir.mktmpdir { |home| Crew.settings(home) }
    codex = platform.argv(config['developer'], '/output', 'read brief')
    claude = platform.argv(config['reviewer'], '/output', 'read brief')
    refute_includes codex, '--model'
    assert_includes claude, '--model'
    assert_equal ['--', 'read brief'], codex.last(2)
    assert_equal ['--', 'read brief'], claude.last(2)
  end

  def test_real_macos_policy
    skip 'Run outside a nested sandbox with CREW_POLICY_TEST=1' unless ENV['CREW_POLICY_TEST'] == '1'
    Dir.mktmpdir('crew-', __dir__) do |dir|
      source = "#{dir}/source"
      work = "#{dir}/work"
      out = "#{dir}/out"
      tmp = "#{dir}/tmp"
      [source, work, out, tmp].each { |d| Dir.mkdir(d) }
      Crew.git(source, 'init', '-q')
      Crew.git(work, 'init', '-q')
      File.write("#{source}/keep", 'user')
      [true, false].each do |writer|
        policy = Crew::Platform.new.sandbox(writer ? [work, out, tmp] : [out, tmp], [source])
        Crew.command(*policy, '/usr/bin/env', "CLAUDE_CODE_TMPDIR=#{tmp}", '/bin/sh', '-c',
                     'mkdir -p "$CLAUDE_CODE_TMPDIR/claude-$(id -u)/work"')
        assert Dir.exist?("#{tmp}/claude-#{Process.uid}/work")
        assert_equal '', Crew.command(*policy, '/usr/bin/touch', "#{out}/report")
        _, _, status = Open3.capture3(*policy, '/usr/bin/touch', "#{work}/edit")
        assert_equal writer, status.success?
        assert_raises(RuntimeError) { Crew.command(*policy, '/usr/bin/touch', "#{work}/.git/config") }
        assert_raises(RuntimeError) { Crew.command(*policy, '/bin/rm', "#{source}/keep") }
        assert_raises(RuntimeError) { Crew.command(*policy, 'git', '-C', source, 'status') }
        assert_equal 'user', File.read("#{source}/keep")
        assert_includes Crew.git(source, 'status', '--porcelain'), 'keep'
      end
    end
  end

  def test_native_codex_sandbox
    skip 'Run on a Codex host with CREW_POLICY_TEST=1' unless ENV['CREW_POLICY_TEST'] == '1'
    Dir.mktmpdir('crew-', __dir__) do |dir|
      work = "#{dir}/work"
      out = "#{dir}/out"
      [work, out].each { |d| Dir.mkdir(d) }
      Crew.git(work, 'init', '-q')
      cmd = ['codex', 'sandbox', '-c', 'sandbox_mode="workspace-write"'] + Crew::Platform.new.codex_policy + ['--']
      assert_equal '', Crew.command(*cmd, '/usr/bin/touch', "#{work}/file", dir: work)
      assert_equal '', Crew.command(*cmd, '/usr/bin/touch', "#{out}/report", dir: out)
      assert_raises(RuntimeError) { Crew.command(*cmd, '/usr/bin/touch', "#{work}/x", dir: out) }
      assert_raises(RuntimeError) { Crew.command(*cmd, '/usr/bin/touch', "#{dir}/outside", dir: work) }
      assert_raises(RuntimeError) { Crew.command(*cmd, 'git', 'add', 'file', dir: work) }
      assert_equal '?? file', Crew.git(work, 'status', '--porcelain')
    end
  end
end
