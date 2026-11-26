# HTTP client for the internal Go services: shared service token, hard timeouts, traced by OpenTelemetry.
module Upstream
  class Error < StandardError
    attr_reader :status

    def initialize(message, status = 502)
      super(message)
      @status = status
    end
  end

  COUNTER =
    if Prometheus::Client.registry.exist?(:bff_upstream_requests_total)
      Prometheus::Client.registry.get(:bff_upstream_requests_total)
    else
      Prometheus::Client.registry.counter(:bff_upstream_requests_total, docstring: "Calls from the BFF to Go services", labels: %i[service status])
    end

  def self.uri(service, path)
    URI("#{ENV.fetch("#{service.to_s.upcase}_URL")}#{path}")
  end

  def self.build(method, uri, body)
    req = (method == :post ? Net::HTTP::Post : Net::HTTP::Get).new(uri)
    req["Content-Type"] = "application/json"
    req["X-Service-Token"] = ENV.fetch("SERVICE_TOKEN")
    req.body = body.to_json if body
    req
  end

  def self.call(service, method, path, body = nil)
    u = uri(service, path)
    res = Net::HTTP.start(u.host, u.port, open_timeout: 2, read_timeout: 20) { |http| http.request(build(method, u, body)) }
    COUNTER.increment(labels: { service: service.to_s, status: res.code })
    raise Error.new("#{service} responded #{res.code}", res.code.to_i) unless res.is_a?(Net::HTTPSuccess)
    JSON.parse(res.body)
  rescue Net::OpenTimeout, Net::ReadTimeout, SystemCallError, SocketError => e
    COUNTER.increment(labels: { service: service.to_s, status: "error" })
    raise Error, "#{service} unavailable: #{e.class}"
  end

  def self.get(service, path) = call(service, :get, path)
  def self.post(service, path, body = {}) = call(service, :post, path, body)

  # Streams the upstream response body (SSE) chunk by chunk.
  def self.stream(service, path, body)
    u = uri(service, path)
    Net::HTTP.start(u.host, u.port, open_timeout: 2, read_timeout: 90) do |http|
      http.request(build(:post, u, body)) do |res|
        COUNTER.increment(labels: { service: service.to_s, status: res.code })
        raise Error.new("#{service} responded #{res.code}", res.code.to_i) unless res.is_a?(Net::HTTPSuccess)
        res.read_body { |chunk| yield chunk }
      end
    end
  end
end
