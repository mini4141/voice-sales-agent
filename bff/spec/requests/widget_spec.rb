require "rails_helper"

RSpec.describe "Widget API", type: :request do
  let(:merchant) { Merchant.create!(name: "W", allowed_origins: [ "http://shop.example" ]) }

  it "serves config to an allow-listed origin with CORS headers" do
    get "/w/#{merchant.widget_key}/config", headers: { "Origin" => "http://shop.example" }
    expect(response).to have_http_status(:ok)
    expect(response.headers["Access-Control-Allow-Origin"]).to eq("http://shop.example")
    expect(json["name"]).to eq("Aki")
  end

  it "blocks origins that are not on the merchant allow-list" do
    get "/w/#{merchant.widget_key}/config", headers: { "Origin" => "http://evil.example" }
    expect(response).to have_http_status(:forbidden)
    expect(response.headers["Access-Control-Allow-Origin"]).to be_nil
  end

  it "starts a conversation through the Go conversation service" do
    stub_request(:post, "http://conversation.test/conversations")
      .with(body: hash_including("merchant_id" => merchant.id)).to_return(status: 201, body: { id: "c-1" }.to_json)
    post "/w/#{merchant.widget_key}/conversations", headers: { "Origin" => "http://shop.example" }, as: :json
    expect(response).to have_http_status(:created)
    expect(json["id"]).to eq("c-1")
  end
end
