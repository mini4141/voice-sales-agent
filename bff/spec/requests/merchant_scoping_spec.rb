require "rails_helper"

RSpec.describe "Merchant scoping", type: :request do
  it "does not let merchant B read merchant A analytics or conversations" do
    a = signup!(email: "a@example.com", name: "A").merchant
    conv = Conversation.create!(merchant: a, turns: 2, recommendations_shown: 3, add_to_cart: 1, checkout_started: 1, first_query: "tent")

    get "/api/analytics/funnel"
    expect(json["funnel"]).to include("conversations" => 1, "with_recommendation" => 1, "add_to_cart" => 1, "checkout_started" => 1)
    get "/api/conversations/#{conv.id}"
    expect(response).to have_http_status(:ok)

    cookies.delete("vsa_token")
    signup!(email: "b@example.com", name: "B")
    get "/api/analytics/funnel"
    expect(json["funnel"]["conversations"]).to eq(0)
    get "/api/conversations/#{conv.id}"
    expect(response).to have_http_status(:not_found)
  end
end
