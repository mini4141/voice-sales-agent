module RequestHelpers
  def signup!(email: "owner@example.com", name: "Shop A", origins: [])
    post "/api/auth/signup", params: { email: email, password: "password123", merchant_name: name }, as: :json
    expect(response).to have_http_status(:created)
    user = User.find_by!(email: email)
    user.merchant.update!(allowed_origins: origins)
    user
  end

  def json = JSON.parse(response.body)
end

RSpec.configure { |c| c.include RequestHelpers, type: :request }
