require "active_support/core_ext/integer/time"

Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false
  config.force_ssl = false # TLS terminates at the ALB / CloudFront
  config.logger = ActiveSupport::Logger.new($stdout)
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "info")
  config.active_support.report_deprecations = false
  config.active_record.attributes_for_inspect = [ :id ]

  config.lograge.enabled = true
  config.lograge.formatter = Lograge::Formatters::Json.new
  config.lograge.custom_options = lambda do |event|
    span = OpenTelemetry::Trace.current_span.context if defined?(OpenTelemetry::Trace)
    { trace_id: (span&.valid? ? span.hex_trace_id : nil), path: event.payload[:path] }.compact
  end
  config.lograge.ignore_actions = %w[HealthController#show]
end
