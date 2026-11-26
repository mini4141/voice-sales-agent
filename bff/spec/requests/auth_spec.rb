require "rails_helper"

RSpec.describe "Auth", type: :request do
  before do
    stub_request(:get, %r{http://scraper.test/merchants/}).to_return(status: 404, body: "{}")
    stub_request(:get, %r{http://recommender.test/products}).to_return(body: { total: 0, indexed: 0 }.to_json)
  end

  it "signs up, sets an HttpOnly JWT cookie and logs in" do
    signup!
    expect(response.headers["Set-Cookie"]).to match(/vsa_token=.*HttpOnly/i)
    expect(json["merchant"]["widget_key"]).to start_with("wk_")

    post "/api/auth/login", params: { email: "owner@example.com", password: "password123" }, as: :json
    expect(response).to have_http_status(:ok)

    get "/api/merchant"
    expect(response).to have_http_status(:ok)
    expect(json["name"]).to eq("Shop A")
  end

  it "rejects protected endpoints without a token" do
    get "/api/merchant"
    expect(response).to have_http_status(:unauthorized)
  end

  it "encrypts the Shopify token at rest" do
    user = signup!
    patch "/api/merchant", params: { shopify_token: "shpat_secret" }, as: :json
    raw = ActiveRecord::Base.connection.select_value("SELECT enc_shopify_token FROM merchants WHERE id = #{user.merchant_id}")
    expect(raw).not_to include("shpat_secret")
    expect(user.merchant.reload.enc_shopify_token).to eq("shpat_secret")
  end
end
