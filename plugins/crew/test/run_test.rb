require 'minitest/autorun'
require_relative '../lib/evidence'

class FakeRex < Crew::Platform
  attr_accessor :lost, :interrupted, :renamed
  attr_reader :roles

  def check(_workers, roles)
    @roles = roles
  end

  def sandbox(*)
    ['/usr/bin/env']
  end

  def inventory(_session)
    return [{ 'block_id' => 'block:worker', 'label' => 'other' }] if renamed
    [{ 'block_id' => 'block:anchor' }]
  end

  def blocks(_session, label)
    lost ? [] : [{ 'block_id' => 'block:worker', 'label' => label }]
  end

  def observe(*)
    []
  end

  def launch(*)
    raise 'Interrupted' if interrupted
  end
end

class RunTest < Minitest::Test
  def setup
    @tmp = Dir.mktmpdir('crew-', __dir__)
    @repo = "#{@tmp}/source"
    @root = "#{@tmp}/run"
    @intake = "#{@tmp}/intake.json"
    Dir.mkdir(@root)
    Dir.mkdir(@repo)
    Crew.git(@repo, 'init', '-q')
    Crew.git(@repo, 'config', 'user.name', 'Test')
    Crew.git(@repo, 'config', 'user.email', 'test@example.org')
    Crew.git(@repo, 'config', 'commit.gpgsign', 'false')
    File.write("#{@repo}/code", 'base')
    Crew.git(@repo, 'add', 'code')
    Crew.git(@repo, 'commit', '-qm', 'base')
    File.write("#{@repo}/code", 'user edits')
    @platform = FakeRex.new
    @data = { 'task' => 'change code', 'goal' => 'done', 'criteria' => ['works'], 'checks' => [['/usr/bin/true']],
              'constraints' => [], 'exclusions' => [], 'assumptions' => [], 'decisions' => [], 'guidance' => [],
              'plan' => 'short', 'specification' => 'spec', 'test_paths' => ['tests'], 'explicit' => true, 'skip_allowed' => true, 'skip_reason' => 'bounded' }
  end

  def teardown
    FileUtils.remove_entry(@tmp)
  end

  def call(*args)
    Crew::Run.new(@root, @platform).execute(*args)
  end

  def start(mode)
    Crew.write(@intake, @data.merge('mode' => mode))
    call('start', @repo, @intake)
  end

  def dispatch
    call('dispatch', 'session:test', 'block:anchor')['active']
  end

  def report(a, extra = {})
    data = a.slice('id', 'step', 'candidate').merge('summary' => 'ok', 'outcome' => 'PASS',
      'guidance' => 'checked', 'results' => { 'works' => 'evidence' }, 'document' => 'plan',
      'scenarios' => { 'works' => ['/usr/bin/true'] }, 'checks' => 'ran', 'deviations' => 'none',
      'spec' => 'ok', 'standards' => 'ok')
    if a['writer']
      file = a['step'] == 'test' ? 'tests' : 'code'
      File.write(File.join(a['dir'], file), a['id'])
      data['files'] = [file]
    end
    Crew.write(File.join(a['out'], 'report.json'), data.merge(extra))
  end

  def step(extra = {})
    a = dispatch
    report(a, extra)
    result = call('collect', a['id'])
    return result unless result['pending']
    call('integrate', result['pending']['digest'], 'fix: change code')
  end

  def approve
    call('approve', call('status')['revision'], 'approved')
  end

  def test_modes
    expected = { 'quick' => %w[build], 'light' => %w[build review],
      'normal' => %w[plan build test review], 'thorough' => %w[plan challenge scenarios build test review edge] }
    expected.each do |mode, steps|
      @root = "#{@tmp}/#{mode}"
      Dir.mkdir(@root)
      result = start(mode)
      assert_equal %w[developer reviewer], @platform.roles if mode == 'light'
      until result['closed']
        result = case result['next']
                 when 'approve' then approve
                 when 'verify', 'close' then call(result['next'], 'diff checked')
                 else step
                 end
      end
      assert_equal steps, result['attempts'].map { |a| a['step'] }
      assert_equal 'user edits', File.read("#{@repo}/code")
      assert_equal result['candidate'], Crew.git(result['tree'], 'rev-parse', 'HEAD')
      assert_equal 2, result['checks'].last['results'].size if mode == 'thorough'
    end
  end

  def test_approval
    initial = start('light')
    assert_raises(RuntimeError) { dispatch }
    approve
    Crew.write(@intake, @data.merge('mode' => 'light', 'plan' => 'changed'))
    call('revise', @intake, 'new plan')
    assert_raises(RuntimeError) { call('approve', initial['revision'], 'yes') }
    assert_raises(RuntimeError) { dispatch }
  end

  def test_recovery
    start('normal')
    @platform.interrupted = true
    assert_raises(RuntimeError) { dispatch }
    @platform.lost = true
    assert_raises(RuntimeError) { call('reconcile') }
    assert_raises(RuntimeError) { dispatch }
    @platform.lost = false
    a = call('reconcile')['active']
    assert_equal 'block:worker', a['block']
    assert_raises(RuntimeError) { call('collect', a['id']) }
    [{ 'id' => 'old' }, { 'candidate' => 'old' }, { 'outcome' => 'UNKNOWN' }].each do |bad|
      report(a, bad)
      assert_raises(RuntimeError) { call('collect', a['id']) }
    end
    report(a)
    assert_equal 'approve', call('collect', a['id'])['next']
    assert_raises(RuntimeError) { call('collect', a['id']) }
  end

  def test_quick_stops
    start('quick')
    assert_equal 'upgrade', step('outcome' => 'BLOCKED', 'unblock' => 'design')['next']
    assert_raises(RuntimeError) { dispatch }
  end

  def test_collision
    tree = start('quick')['tree']
    Dir.mkdir(tree)
    File.write("#{tree}/keep", 'keep')
    assert_raises(RuntimeError) { dispatch }
    assert_equal 'keep', File.read("#{tree}/keep")
  end

  def test_guidance
    guide = "#{@tmp}/guide"
    File.write(guide, 'Rust')
    @data['guidance'] << { 'source' => 'guide', 'path' => guide, 'required' => true,
                           'sha256' => Digest::SHA256.file(guide).hexdigest, 'scope' => '*.rs', 'rules' => 'Rust' }
    start('light')
    approve
    a = dispatch
    assert_includes File.read(a['brief']), '*.rs'
    report(a, 'outcome' => 'BLOCKED', 'unblock' => 'retry')
    call('collect', a['id'])
    File.unlink(guide)
    assert_raises(Errno::ENOENT) { dispatch }
  end

  def test_correction_limit
    start('light')
    approve
    step
    3.times do |i|
      call('verify', 'checked')
      findings = %w[mechanical behavioral].map do |kind|
        { 'kind' => kind, 'axis' => 'spec', 'severity' => 'major', 'location' => 'code', 'detail' => 'bug' }
      end
      result = step('outcome' => 'ISSUES', 'findings' => findings)
      if i == 2
        assert_equal 'escalate', result['next']
      else
        assert_equal 'behavioral', result['next']
        assert_equal 'mechanical', step['next']
        step
      end
    end
  end

  def test_nits_and_invalid_severity
    start('light')
    approve
    step
    call('verify', 'checked')
    a = dispatch
    f = { 'kind' => 'mechanical', 'axis' => 'standards', 'location' => 'code', 'detail' => 'style' }
    report(a, 'outcome' => 'ISSUES', 'findings' => [f.merge('severity' => 'other')])
    assert_raises(RuntimeError) { call('collect', a['id']) }
    report(a, 'outcome' => 'ISSUES', 'findings' => [f.merge('severity' => 'nit')])
    result = call('collect', a['id'])
    assert_equal 'close', result['next']
    assert_equal 'style', result['nits'].first['detail']
    assert_equal 0, result['round']
  end

  def test_tester_scope
    start('normal')
    step
    approve
    step
    a = dispatch
    File.write(File.join(a['dir'], 'code'), 'production')
    report(a, 'files' => ['code'])
    assert_includes assert_raises(RuntimeError) { call('collect', a['id']) }.message, 'test scope'
    assert_nil call('status')['pending']
  end

  def test_changed_guidance
    file = "#{@tmp}/rules"
    File.write(file, 'first')
    @data['guidance'] << { 'source' => 'file', 'path' => file, 'required' => true,
                            'sha256' => Digest::SHA256.file(file).hexdigest, 'scope' => '**', 'rules' => 'first' }
    start('quick')
    step
    call('verify', 'checked')
    File.write(file, 'second')
    assert_raises(RuntimeError) { call('resume') }
    assert_raises(RuntimeError) { call('close', 'checked') }
    refute call('status')['closed']
  end

  def test_renamed_pane_and_retry
    start('light')
    approve
    a = dispatch
    @platform.renamed = true
    assert_raises(RuntimeError) { call('abandon', a['id'], 'lost') }
    @platform.renamed = false
    report(a, 'outcome' => 'BLOCKED', 'unblock' => 'need input')
    assert call('collect', a['id'])['blocked']
    dispatch
    refute call('status')['blocked']
  end

  def test_resume_drift
    start('quick')
    tree = step['tree']
    Crew.git(tree, 'commit', '--allow-empty', '-qm', 'unexpected')
    assert_includes assert_raises(RuntimeError) { call('resume') }.message, 'Candidate changed'
  end

  def test_failed_final_check
    flag = "#{@tmp}/flag"
    File.write(flag, 'ready')
    @data['checks'] = [['/bin/test', '-f', flag]]
    start('light')
    approve
    step
    call('verify', 'checked')
    step
    File.unlink(flag)
    assert_raises(RuntimeError) { call('close', 'reviewed') }
    result = call('status')
    refute result['closed']
    refute result['checks'].last['results'].last['pass']
  end

  def test_locked_state
    start('light')
    File.open("#{@root}/lock", 'a') do |file|
      file.flock(File::LOCK_EX)
      assert_raises(RuntimeError) { call('resume') }
    end
  end

  def test_edited_plan_blocks_build
    start('normal')
    result = step
    approve
    File.write(File.join(@root, result['attempts'].first['folder'], 'plan.md'), 'changed')
    assert_includes assert_raises(RuntimeError) { dispatch }.message, 'reapprove'
    refute File.exist?(result['tree'])
  end

  def test_interrupted_mutation
    @data['checks'] = [['ruby', '-e', "File.write('code', 'mutated'); Process.kill('KILL', Process.pid)"]]
    start('quick')
    tree = step['tree']
    before = File.read("#{tree}/code")
    assert_raises(RuntimeError) { call('verify', 'checked') }
    assert_equal 'upgrade', call('status')['next']
    assert_equal before, File.read("#{tree}/code")
    assert_equal 'user edits', File.read("#{@repo}/code")
  end

  def test_snapshot_and_conditional_skill
    @data['skills'] = { 'junior' => ["#{@tmp}/missing"] }
    initial = start('light')
    changed = initial['workers'].merge('developer' => initial['workers']['reviewer'])
    Crew.stub(:settings, changed) do
      resumed = call('resume')
      assert resumed['configuration_changed']
      assert_equal initial['workers'], resumed['workers']
      approve
      assert_equal initial['workers']['developer'], dispatch['worker']
    end
  end

  def test_missing_required_skill
    @data['skills'] = { 'reviewer' => ["#{@tmp}/missing"] }
    assert_includes assert_raises(RuntimeError) { start('light') }.message, 'reviewer'
  end

  def test_review_rejects_pre_test_commit
    start('normal')
    step
    approve
    build = step
    tested = step
    refute_equal build['candidate'], tested['candidate']
    call('verify', 'diff inspected')
    a = dispatch
    report(a, 'candidate' => build['candidate'])
    assert_includes assert_raises(RuntimeError) { call('collect', a['id']) }.message, 'Stale candidate'
    report(a)
    assert_equal 'close', call('collect', a['id'])['next']
  end
  def test_readable_directories_and_history
    start('normal')
    @data['slug'] = '../../Fix Issue!'
    Crew.write(@intake, @data)
    first = Crew::Artifacts.create(@repo, @intake, @tmp)
    assert_equal "#{@tmp}/crew/source/fix-issue", first
    assert_equal "#{first}-2", Crew::Artifacts.create(@repo, @intake, @tmp)
    a = dispatch
    assert_equal 'architect', a['folder']
    report(a, 'outcome' => 'BLOCKED', 'unblock' => 'retry')
    call('collect', a['id'])
    b = dispatch
    assert_equal 'architect-2', b['folder']
    report(b)
    call('collect', b['id'])
    history = "#{@root}/events.jsonl"
    events = File.readlines(history)
    assert_equal (1..events.size).to_a, events.map { |line| JSON.parse(line)['seq'] }
    assert_equal %w[BLOCKED PASS], events.map { |line| JSON.parse(line)['outcome'] }.compact
    assert_includes File.read("#{@root}/README.md"), 'architect-2/report.json'
    File.write(history, events[0...-1].join)
    call('resume')
    assert_equal 1, File.readlines(history).count(events.last)
    # An older attempt used its opaque id as the folder name.
    snapshot = call('status')
    legacy = snapshot['attempts'].last
    File.rename("#{@root}/#{legacy.delete('folder')}", "#{@root}/#{legacy['id']}")
    Crew.write("#{@root}/state.json", snapshot)
    assert_equal 'approve', call('resume')['next']
  end

  def test_versioned_alias_is_preserved
    start('normal')
    a = dispatch
    report(a)
    effort = a['worker']['effort']
    assert_raises(RuntimeError) { call('collect', a['id'], 'Sonnet 5', effort) }
    result = call('collect', a['id'], 'Opus 5.5', effort)
    assert_equal 'Opus 5.5', result['attempts'].last['runtime']['model']
  end

  def test_observed_settings_are_distinct
    start('normal')
    a = dispatch
    report(a, 'actual_model' => 'self-report')
    assert_raises(RuntimeError) { call('collect', a['id'], 'opus', 'low') }
    result = call('collect', a['id'], 'opus', 'low', 'approved for this run')
    entry = result['attempts'].last
    assert_equal 'low', entry['runtime']['effort']
    assert_equal a['worker'], entry['worker']
    assert_equal 'self-report', entry['report']['actual_model']
    assert_equal 'approved for this run', entry['runtime']['approval']
  end

  def test_reviewed_subject_and_interrupted_commit
    start('quick')
    a = dispatch
    report(a)
    result = call('collect', a['id'])
    assert_nil result['attempts'].first['runtime']['effort']
    digest = result['pending']['digest']
    tree = result['tree']
    ['Crew build', 'fix: Bad', 'feat: too long ' + 'x' * 50, "fix: edit\nfooter"].each do |bad|
      assert_raises(RuntimeError) { call('integrate', digest, bad) }
    end
    subject = 'fix(core): correct heading'
    hook = File.join(@repo, '.git', 'hooks', 'pre-commit')
    File.write(hook, "#!/bin/sh\nexit 1\n")
    File.chmod(0700, hook)
    Crew.git(tree, 'config', 'core.hooksPath', File.dirname(hook))
    assert_raises(RuntimeError) { call('integrate', digest, subject) }
    File.unlink(hook)
    assert_raises(RuntimeError) { call('integrate', digest, 'chore: change subject') }
    call('integrate', digest)
    assert_equal subject, Crew.git(tree, 'log', '-1', '--format=%s')
    assert_equal result['base'], Crew.git(tree, 'rev-parse', 'HEAD^')
  end

  def test_wait_checks_without_advancing
    start('quick')
    a = dispatch
    assert_equal 'timeout', call('wait', a['id'], '0')['reason']
    @platform.stub(:observe, [{ 'state' => 'blocked' }]) do
      assert_equal 'blocked', call('wait', a['id'], '0')['reason']
    end
    @platform.stub(:observe, [{ 'state' => 'done' }]) do
      assert_equal 'done', call('wait', a['id'], '0')['reason']
      assert_raises(RuntimeError) { call('collect', a['id']) }
    end
    report(a)
    assert_equal 'report', call('wait', a['id'], '0')['reason']
    assert_equal a['id'], call('status')['active']['id']
    assert_raises(RuntimeError) { call('wait', 'stale', '0') }
  end

  def test_cleanup_preserves_artifacts_and_refuses_user_changes
    start('quick')
    result = step
    a = result['attempts'].first
    assert_raises(RuntimeError) { call('cleanup', a['id']) }
    call('verify', 'checked')
    call('close', 'checked')
    @platform.renamed = true
    assert_raises(RuntimeError) { call('cleanup', a['id']) }
    @platform.renamed = false
    new_file = File.join(a['dir'], 'extra')
    File.write(new_file, 'keep')
    assert_raises(RuntimeError) { call('cleanup', a['id']) }
    assert_equal 'keep', File.read(new_file)
    File.unlink(new_file)
    call('cleanup', a['id'])
    refute File.exist?(a['dir'])
    assert_equal a['report'], Crew.read(a['archive'])
    assert_equal result['candidate'], Crew.git(result['tree'], 'rev-parse', 'HEAD')
  end
end
