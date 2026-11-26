# Tracing: W3C trace context in/out (Rack in, Net::HTTP out, ActiveRecord/PG), exported over OTLP.
if ENV["OTEL_EXPORTER_OTLP_ENDPOINT"].present?
  require "opentelemetry/sdk"
  require "opentelemetry/exporter/otlp"
  require "opentelemetry/instrumentation/all"

  # AWS X-Ray only accepts trace ids whose first 4 bytes are the epoch seconds. The BFF is the root of every
  # request, so generating X-Ray-compatible ids here is enough: the Go services inherit the trace id via traceparent.
  module XRayIdGenerator
    def self.generate_trace_id = [ Time.now.to_i ].pack("N") + SecureRandom.random_bytes(12)
    def self.generate_span_id = SecureRandom.random_bytes(8)
  end

  OpenTelemetry::SDK.configure do |c|
    c.service_name = "bff"
    c.id_generator = XRayIdGenerator if ENV["OTEL_TRACE_ID_FORMAT"] == "xray"
    c.use_all
  end
end
