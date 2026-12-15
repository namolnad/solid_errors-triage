# frozen_string_literal: true

require "test_helper"

class ConfigurationTest < TriageTestCase
  def test_sensible_defaults
    config = SolidErrorsTriage.config

    # Solid Errors itself emails the first occurrence.
    assert_equal [ 10, 100, 1_000 ], config.counts
    assert config.notify_on_resolved?
    assert_nil config.destroy_after
    assert_equal 3_600, config.rate_quiet
  end

  def test_loads_a_yaml_file
    path = File.expand_path("tmp_solid_errors.yml", __dir__)
    File.write(path, <<~YAML)
      notification_triggers:
        lifecycle:
          resolved: false
        counts: [2, 20]
        rate_threshold:
          count: 5
          window: 60
      destroy_resolved_after_days: 90
    YAML

    SolidErrorsTriage.config.load_file(path)

    assert_equal [ 2, 20 ], SolidErrorsTriage.config.counts
    assert_equal({ count: 5, window: 60 }, SolidErrorsTriage.config.rate_threshold)
    refute SolidErrorsTriage.config.notify_on_resolved?
    assert_equal 90 * 86_400, SolidErrorsTriage.config.destroy_after
  ensure
    File.delete(path) if path && File.exist?(path)
  end

  def test_a_missing_file_leaves_the_defaults_alone
    SolidErrorsTriage.config.load_file("/nowhere/solid_errors.yml")
    assert_equal [ 10, 100, 1_000 ], SolidErrorsTriage.config.counts
  end

  # Solid Errors 0.10 groups by config.solid_errors.fingerprint, so a normalizer
  # left in place would stop grouping without a word.
  def test_a_normalizer_raises_naming_the_fingerprint_setting
    error = assert_raises(SolidErrorsTriage::Configuration::RemovedOption) do
      SolidErrorsTriage.configure { |c| c.normalize(->(_error) { nil }) }
    end
    assert_includes error.message, "config.solid_errors.fingerprint"
  end

  WITHHOLD = { withhold_job_arguments: "record_arguments", withhold_request_params: "record_params" }.freeze

  # Withholding is Solid Errors 0.10's default, so true loses nothing.
  def test_withholding_set_to_true_warns_and_is_ignored
    WITHHOLD.each do |option, replacement|
      _, stderr = capture_io { SolidErrorsTriage.configure { |c| c.public_send(:"#{option}=", true) } }
      assert_match(/DEPRECATION: .*#{option}.*config\.solid_errors\.#{replacement}/, stderr)
      assert_equal 1, stderr.lines.count
    end
  end

  # false asked for the inputs to be recorded, which now takes Solid Errors' setting.
  def test_withholding_set_to_false_raises_naming_the_record_setting
    WITHHOLD.each do |option, replacement|
      error = assert_raises(SolidErrorsTriage::Configuration::RemovedOption) do
        SolidErrorsTriage.configure { |c| c.public_send(:"#{option}=", false) }
      end
      assert_includes error.message, "config.solid_errors.#{replacement} = true"
    end
  end

  def test_withholding_left_blank_in_the_yaml_file_is_ignored
    path = write_yaml("withhold_job_arguments:\nwithhold_request_params:\n")

    _, stderr = capture_io { SolidErrorsTriage.config.load_file(path) }

    assert_empty stderr
  ensure
    File.delete(path) if path && File.exist?(path)
  end

  def test_withholding_true_in_the_yaml_file_warns_and_loads_the_rest
    path = write_yaml("destroy_resolved_after_days: 90\nwithhold_job_arguments: true\nwithhold_request_params: true\n")

    _, stderr = capture_io { SolidErrorsTriage.config.load_file(path) }

    assert_equal 2, stderr.lines.grep(/DEPRECATION/).count
    assert_equal 90 * 86_400, SolidErrorsTriage.config.destroy_after
  ensure
    File.delete(path) if path && File.exist?(path)
  end

  def test_withholding_false_in_the_yaml_file_raises
    path = write_yaml("withhold_request_params: false\n")

    error = assert_raises(SolidErrorsTriage::Configuration::RemovedOption) do
      SolidErrorsTriage.config.load_file(path)
    end
    assert_includes error.message, "config.solid_errors.record_params"
  ensure
    File.delete(path) if path && File.exist?(path)
  end

  private

  def write_yaml(body)
    File.expand_path("tmp_removed_solid_errors.yml", __dir__).tap { |path| File.write(path, body) }
  end
end
