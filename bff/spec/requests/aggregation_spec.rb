require "rails_helper"

RSpec.describe "BFF aggregation", type: :request do
  it "starts a crawl by calling the scraper with the service token, then aggregates job + catalogue" do
    user = signup!
    user.merchant.update!(shop_url: "http://demo-shop")

    job = stub_request(:post, "http://scraper.test/jobs")
          .with(headers: { "X-Service-Token" => "test-service-token" },
                body: hash_including("merchant_id" => user.merchant_id, "type" => "crawl", "url" => "http://demo-shop"))
          .to_return(status: 202, body: { job_id: "abc123" }.to_json)
    post "/api/merchant/crawl", as: :json
    expect(response).to have_http_status(:accepted)
    expect(json["job_id"]).to eq("abc123")
    expect(job).to have_been_requested

    stub_request(:get, "http://scraper.test/merchants/#{user.merchant_id}/job")
      .to_return(body: { id: "abc123", status: "done", found: 40, indexed: 40 }.to_json)
    stub_request(:get, %r{http://recommender.test/products})
      .to_return(body: { products: [], total: 40, indexed: 40 }.to_json)
    get "/api/merchant"
    expect(json["crawl"]).to include("status" => "done", "indexed" => 40)
    expect(json["catalogue"]).to eq("total" => 40, "indexed" => 40)
  end

  it "verifies the Shopify webhook HMAC before forwarding to the scraper" do
    m = Merchant.create!(name: "Shopify shop", shop_url: "demo.myshopify.com")
    body = { id: 7, title: "Tent", variants: [ { price: "100.00" } ] }.to_json
    sig = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", "test-webhook-secret", body))
    fwd = stub_request(:post, "http://scraper.test/webhooks/products-update")
          .with(body: hash_including("merchant_id" => m.id)).to_return(body: { ok: true }.to_json)

    post "/api/webhooks/shopify", params: body, headers: { "Content-Type" => "application/json", "X-Shopify-Shop-Domain" => "demo.myshopify.com", "X-Shopify-Hmac-Sha256" => "bad" }
    expect(response).to have_http_status(:unauthorized)
    post "/api/webhooks/shopify", params: body, headers: { "Content-Type" => "application/json", "X-Shopify-Shop-Domain" => "demo.myshopify.com", "X-Shopify-Hmac-Sha256" => sig }
    expect(response).to have_http_status(:ok)
    expect(fwd).to have_been_requested.once
  end
end
