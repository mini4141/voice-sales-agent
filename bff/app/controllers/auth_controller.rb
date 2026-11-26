class AuthController < ApplicationController
  def signup
    user = nil
    ActiveRecord::Base.transaction do
      merchant = Merchant.create!(name: params[:merchant_name].presence || "My shop", shop_url: params[:shop_url].presence)
      user = merchant.users.create!(email: params[:email], password: params[:password])
    end
    set_session_cookie(user)
    render json: { user: { id: user.id, email: user.email }, merchant: merchant_json(user.merchant) }, status: :created
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
  end

  def login
    user = User.find_by(email: params[:email].to_s.strip.downcase)
    if user&.authenticate(params[:password].to_s)
      set_session_cookie(user)
      render json: { user: { id: user.id, email: user.email }, merchant: merchant_json(user.merchant) }
    else
      render json: { error: "invalid email or password" }, status: :unauthorized
    end
  end

  def logout
    cookies.delete(COOKIE, path: "/")
    head :no_content
  end
end
