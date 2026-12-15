# frozen_string_literal: true

require "solid_errors_triage/version"
require "solid_errors_triage/configuration"
require "solid_errors_triage/policy"
require "solid_errors_triage/rate_gate"

if defined?(::Rails::Engine)
  require "solid_errors"
  require "solid_errors_triage/engine"
end

module SolidErrorsTriage
  autoload :Notifier, "solid_errors_triage/notifier"
  autoload :CleanupJob, "solid_errors_triage/cleanup_job"

  class << self
    def config
      @config ||= Configuration.new
    end

    def configure
      yield config
      @policy = nil
    end

    def policy
      @policy ||= Policy.new(config)
    end

    def reset!
      @config = nil
      @policy = nil
      RateGate.reset!
    end

    # Set as Solid Errors' email_subject, for its own emails and Notifier's alike.
    # Solid Errors puts email_subject_prefix in front.
    def subject(error:, occurrence:, reason:)
      ordinal = error.occurrences.where(id: ..occurrence.id).count.ordinalize if reason == :milestone
      policy.subject_for(reason: reason, exception_class: error.exception_class,
                         severity_emoji: error.severity_emoji, ordinal: ordinal)
    end
  end
end
