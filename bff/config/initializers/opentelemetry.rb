# Tracing: W3C trace context in/out (Rack in, Net::HTTP out, ActiveRecord/PG), exported over OTLP.
if ENV["OTEL_EXPORTER_OTLP_ENDPOINT"].present?
  require "opentelemetry/sdk"
  require "opentelemetry/exporter/otlp"
  require "opentelemetry/instrumentation/all"

  OpenTelemetry::SDK.configure do |c|
    c.service_name = "bff"
    c.use_all
  end
end
