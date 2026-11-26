# Per-widget-key CORS allow-list: an origin may call /w/:key/* only if the merchant listed it.
module WidgetCors
  def self.allowed?(origin, env)
    key = env["PATH_INFO"].to_s[%r{\A/w/([^/]+)/}, 1]
    return false unless key
    Merchant.where(widget_key: key).pick(:allowed_origins)&.include?(origin) || false
  end
end

Rails.application.config.middleware.insert_before 0, Rack::Cors do
  allow do
    origins ->(source, env) { WidgetCors.allowed?(source, env) }
    resource "/w/*", headers: :any, methods: %i[get post options], max_age: 600
  end
end
