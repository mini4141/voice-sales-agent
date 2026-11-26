require "prometheus/client"
require "prometheus/client/formats/text"

# Rack middleware: records request count/latency by route pattern and serves GET /metrics.
class PrometheusMetrics
  REGISTRY = Prometheus::Client.registry
  REQUESTS = REGISTRY.counter(:http_requests_total, docstring: "HTTP requests", labels: %i[service route code])
  DURATION = REGISTRY.histogram(:http_request_duration_seconds, docstring: "HTTP latency", labels: %i[service route])

  def initialize(app)
    @app = app
  end

  def call(env)
    return [ 200, { "Content-Type" => "text/plain; version=0.0.4" }, [ Prometheus::Client::Formats::Text.marshal(REGISTRY) ] ] if env["PATH_INFO"] == "/metrics"

    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    status, headers, body = @app.call(env)
    record(env, status, started)
    [ status, headers, body ]
  end

  private

  def record(env, status, started)
    route = env["action_dispatch.route_uri_pattern"] || "unmatched"
    REQUESTS.increment(labels: { service: "bff", route: route, code: status.to_s })
    DURATION.observe(Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, labels: { service: "bff", route: route })
  end
end
