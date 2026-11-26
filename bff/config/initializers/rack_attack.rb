# Rate limiting backed by Redis (memory in tests).
Rack::Attack.cache.store =
  if Rails.env.test?
    ActiveSupport::Cache::MemoryStore.new
  else
    ActiveSupport::Cache::RedisCacheStore.new(url: ENV.fetch("REDIS_URL", "redis://localhost:6379/0"), namespace: "rack-attack")
  end

Rack::Attack.throttle("auth/ip", limit: ENV.fetch("RATE_AUTH", 30).to_i, period: 60) do |req|
  req.ip if req.path.start_with?("/api/auth/")
end

Rack::Attack.throttle("widget/key+ip", limit: ENV.fetch("RATE_WIDGET", 120).to_i, period: 60) do |req|
  "#{req.path[%r{\A/w/([^/]+)/}, 1]}:#{req.ip}" if req.path.start_with?("/w/")
end

Rack::Attack.throttled_responder = lambda do |_req|
  [ 429, { "Content-Type" => "application/json", "Retry-After" => "60" }, [ { error: "rate limited" }.to_json ] ]
end
