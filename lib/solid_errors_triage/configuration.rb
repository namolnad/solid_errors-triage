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
    # Raised for an option Solid Errors now handles itself, so an app that still
    # sets one learns at boot where it moved rather than silently losing it.
    class RemovedOption < StandardError; end

    REMOVED_OPTIONS = {
      normalize: "Normalizers are gone: group errors with config.solid_errors.fingerprint " \
                 "(Solid Errors 0.10), a proc taking error: and attributes:. Each occurrence " \
                 "keeps the raw message in context[\"message\"]. See \"Upgrading from 0.3\" in the README.",
      withhold_job_arguments: "withhold_job_arguments is gone: Solid Errors 0.10 records job arguments " \
                              "only when config.solid_errors.record_arguments is true, and it is false by default.",
      withhold_request_params: "withhold_request_params is gone: Solid Errors 0.10 records request params " \
                               "only when config.solid_errors.record_params is true, and it is false by default."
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
      removed = (hash.keys & REMOVED_OPTIONS.keys).first
      raise RemovedOption, REMOVED_OPTIONS.fetch(removed) if removed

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
      raise RemovedOption, REMOVED_OPTIONS.fetch(:normalize)
    end

    def withhold_job_arguments=(_)
      raise RemovedOption, REMOVED_OPTIONS.fetch(:withhold_job_arguments)
    end

    def withhold_request_params=(_)
      raise RemovedOption, REMOVED_OPTIONS.fetch(:withhold_request_params)
    end

    def notify_on_resolved? = @notify_on_resolved == true

    # Seconds between rate-spike emails for one error; `quiet:` in rate_threshold.
    def rate_quiet = (@rate_threshold || {})[:quiet] || DEFAULT_RATE_QUIET
  end
end
