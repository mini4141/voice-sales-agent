class ApplicationController < ActionController::API
  include ActionController::Cookies

  COOKIE = :vsa_token

  rescue_from ActiveRecord::RecordNotFound do
    render json: { error: "not found" }, status: :not_found
  end
  rescue_from Upstream::Error do |e|
    render json: { error: e.message }, status: (e.status == 404 ? :not_found : :bad_gateway)
  end

  private

  # JWT from the HttpOnly cookie (dashboard) or an Authorization: Bearer header (API clients).
  def authenticate!
    token = cookies[COOKIE] || request.authorization.to_s.delete_prefix("Bearer ").presence
    claims = token && JsonWebToken.decode(token)
    @current_user = claims && User.find_by(id: claims["sub"], merchant_id: claims["mid"])
    render json: { error: "unauthorized" }, status: :unauthorized unless @current_user
  end

  def current_merchant = @current_user.merchant

  def set_session_cookie(user)
    cookies[COOKIE] = {
      value: JsonWebToken.encode(user), httponly: true, same_site: :lax, path: "/",
      secure: ENV["COOKIE_SECURE"] == "true", expires: JsonWebToken::TTL.from_now
    }
  end

  def merchant_json(m)
    { id: m.id, name: m.name, shop_url: m.shop_url, persona: m.effective_persona, allowed_origins: m.allowed_origins,
      widget_key: m.widget_key, shopify_connected: m.enc_shopify_token.present? }
  end
end
