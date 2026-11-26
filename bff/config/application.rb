require_relative "boot"

require "rails"
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
require "action_controller/railtie"

Bundler.require(*Rails.groups)

module Bff
  class Application < Rails::Application
    config.load_defaults 8.1
    config.autoload_lib(ignore: %w[assets tasks prometheus_metrics.rb])
    config.api_only = true

    # API-only apps drop cookies; the JWT lives in an HttpOnly cookie, so put them back.
    config.middleware.use ActionDispatch::Cookies
    require_relative "../lib/prometheus_metrics"
    config.middleware.use PrometheusMetrics

    # Schema lives in migrations only (vector column + HNSW index are raw SQL).
    config.active_record.dump_schema_after_migration = false

    # Encrypted merchant secrets (Rails encrypts); keys come from the environment.
    config.active_record.encryption.primary_key = ENV.fetch("AR_ENC_PRIMARY_KEY", "test-primary-key")
    config.active_record.encryption.deterministic_key = ENV.fetch("AR_ENC_DETERMINISTIC_KEY", "test-deterministic-key")
    config.active_record.encryption.key_derivation_salt = ENV.fetch("AR_ENC_KEY_DERIVATION_SALT", "test-salt")

    # JSON logs to stdout.
    config.log_formatter = proc do |severity, time, _prog, msg|
      body = msg.is_a?(String) && msg.start_with?("{") ? JSON.parse(msg) : { msg: msg.to_s }
      { ts: time.utc.iso8601(3), level: severity, service: "bff" }.merge(body).to_json + "\n"
    rescue JSON::ParserError
      { ts: time.utc.iso8601(3), level: severity, service: "bff", msg: msg.to_s }.to_json + "\n"
    end
  end
end
