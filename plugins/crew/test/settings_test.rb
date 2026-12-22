require 'minitest/autorun'
require_relative '../lib/settings'

class SettingsTest < Minitest::Test
  def test_intake
    assert_equal 'normal', Crew.parse('')['mode']
    assert_equal 'thorough', Crew.parse('Use thorough mode to fix it')['mode']
    assert_equal '', Crew.parse('--mode thorough')['task']
    literal = 'Use thorough mode to print "--mode quick" $(exit 3)'
    assert_equal({ 'mode' => 'light', 'task' => literal }, Crew.parse("--mode light #{literal}"))
    ['--mode', '--mode fast', '--mode quick --mode light'].each do |bad|
      assert_raises(RuntimeError) { Crew.parse(bad) }
    end
  end

  def test_layers
    Dir.mktmpdir do |home|
      path = File.join(home, '.config/crew')
      FileUtils.mkdir_p(path)
      base = Crew.settings(home)
      File.write("#{path}/crew.yaml", "workers:\n  developer: {effort: low}")
      local = "#{path}/crew.local.yaml"
      File.write(local, "workers:\n  developer: {provider: claude, model: custom}")
      assert_includes assert_raises(RuntimeError) { Crew.settings(home) }.message, "#{local}: developer"
      File.write(local, "workers:\n  developer: {provider: claude, model: custom, effort: high}")
      result = Crew.settings(home)
      assert_equal 'custom', result['developer']['model']
      assert_equal base['reviewer'], result['reviewer']
    end
  end
end
