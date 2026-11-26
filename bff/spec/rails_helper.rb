ENV["RAILS_ENV"] = "test"
ENV["SERVICE_TOKEN"] = "test-service-token"
ENV["OTEL_EXPORTER_OTLP_ENDPOINT"] = ""
ENV["SCRAPER_URL"] = "http://scraper.test"
ENV["RECOMMENDER_URL"] = "http://recommender.test"
ENV["CONVERSATION_URL"] = "http://conversation.test"
ENV["SHOPIFY_WEBHOOK_SECRET"] = "test-webhook-secret"

require "spec_helper"
require_relative "../config/environment"
require "rspec/rails"
require "webmock/rspec"

Dir[Rails.root.join("spec/support/**/*.rb")].each { |f| require f }

RSpec.configure do |config|
  config.use_transactional_fixtures = true
  config.infer_spec_type_from_file_location!
end
