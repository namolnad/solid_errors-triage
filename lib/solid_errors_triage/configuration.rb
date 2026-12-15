# frozen_string_literal: true

require "yaml"

module SolidErrorsTriage
  # When an error is worth an email.
  #
  # Solid Errors emails on every occurrence out of the box, which for anything
  # recurring trains you to filter the alerts -- and a filtered alert is the same
  # as no alert. With that switched off it still emails new and reopened errors;
  # these are the rules for everything after.
  class Configuration
    # Raised for an option Solid Errors now handles itself, where ignoring it
    # would lose what the app asked for, so the app learns at boot where it moved.
    class RemovedOption < StandardError; end

    NORMALIZE_REMOVED = "config.normalize is gone: group errors with config.solid_errors.fingerprint " \
                        "(Solid Errors 0.10), a proc taking error: and attributes:. Each occurrence " \
                        "keeps the raw message in context[\"message\"]. See \"Upgrading from 0.3\" in the README."

    # Withholding is Solid Errors' default from 0.10, so `true` asks for nothing
    # that is lost and only warns; `false` asked for the inputs to be recorded,
    # which now takes Solid Errors' own setting, so it raises.
    WITHHOLD_REPLACEMENTS = {
      withhold_job_arguments: [ "job arguments", "record_arguments" ],
      withhold_request_params: [ "request params", "record_params" ]
    }.freeze

    DEFAULT_COUNTS = [ 10, 100, 1_000 ].freeze
    DEFAULT_RATE = { count: 30, window: 300 }.freeze
    # A spike that keeps going is one email an hour, not one per window.
    DEFAULT_RATE_QUIET = 3_600

    attr_accessor :counts, :rate_threshold, :notify_on_resolved, :destroy_after

    def initialize
      @counts = DEFAULT_COUNTS.dup
      @rate_threshold = DEFAULT_RATE.dup
      @notify_on_resolved = true
      # Read by the cleanup job rather than set on Solid Errors, because Solid
      # Errors prunes inline on every hundredth occurrence when it has one, which
      # lands a multi-table delete inside the request that just errored.
      @destroy_after = nil
    end

    def load_file(path)
      return self unless File.exist?(path.to_s)

      apply(YAML.load_file(path.to_s, symbolize_names: true) || {})
    end

    def apply(hash)
      WITHHOLD_REPLACEMENTS.each_key { |option| withhold(option, hash[option]) if hash.key?(option) }

      triggers = hash[:notification_triggers] || hash
      lifecycle = triggers[:lifecycle] || {}

      @counts = triggers[:counts] if triggers.key?(:counts)
      @rate_threshold = triggers[:rate_threshold] if triggers.key?(:rate_threshold)
      @notify_on_resolved = lifecycle[:resolved] if lifecycle.key?(:resolved)
      if hash.key?(:destroy_resolved_after_days)
        @destroy_after = Integer(hash[:destroy_resolved_after_days]) * 86_400
      end
      self
    end

    def normalize(*)
      raise RemovedOption, NORMALIZE_REMOVED
    end

    def withhold_job_arguments=(value)
      withhold(:withhold_job_arguments, value)
    end

    def withhold_request_params=(value)
      withhold(:withhold_request_params, value)
    end

    def notify_on_resolved? = @notify_on_resolved == true

    # Seconds between rate-spike emails for one error; `quiet:` in rate_threshold.
    def rate_quiet = (@rate_threshold || {})[:quiet] || DEFAULT_RATE_QUIET

    private

    def withhold(option, value)
      inputs, replacement = WITHHOLD_REPLACEMENTS.fetch(option)
      # A key left blank set nothing, so it is neither a request nor a loss.
      return if value.nil?

      if value == true
        warn "DEPRECATION: solid_errors_triage #{option} is ignored and can be removed: " \
             "Solid Errors 0.10 leaves #{inputs} out unless config.solid_errors.#{replacement} is true."
      else
        raise RemovedOption, "solid_errors_triage #{option} is gone: to record #{inputs}, " \
                             "set config.solid_errors.#{replacement} = true (Solid Errors 0.10; false by default)."
      end
    end
  end
end
