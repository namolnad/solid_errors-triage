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

  # Solid Errors 0.10 groups by config.solid_errors.fingerprint and withholds
  # params and arguments itself, so an app still setting the old options has to
  # hear about it at boot rather than lose them silently.
  def test_a_normalizer_raises_naming_the_fingerprint_setting
    error = assert_raises(SolidErrorsTriage::Configuration::RemovedOption) do
      SolidErrorsTriage.configure { |c| c.normalize(->(_error) { nil }) }
    end
    assert_includes error.message, "config.solid_errors.fingerprint"
  end

  def test_withholding_options_raise_naming_the_record_settings
    { withhold_job_arguments: "record_arguments", withhold_request_params: "record_params" }.each do |option, replacement|
      [ true, false ].each do |value|
        error = assert_raises(SolidErrorsTriage::Configuration::RemovedOption) do
          SolidErrorsTriage.configure { |c| c.public_send(:"#{option}=", value) }
        end
        assert_includes error.message, "config.solid_errors.#{replacement}"
      end
    end
  end

  def test_withholding_options_in_the_yaml_file_raise
    path = File.expand_path("tmp_removed_solid_errors.yml", __dir__)
    File.write(path, "destroy_resolved_after_days: 90\nwithhold_request_params: true\n")

    error = assert_raises(SolidErrorsTriage::Configuration::RemovedOption) do
      SolidErrorsTriage.config.load_file(path)
    end
    assert_includes error.message, "config.solid_errors.record_params"
  ensure
    File.delete(path) if path && File.exist?(path)
  end
end
