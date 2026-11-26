# Shopify products/update webhook: HMAC-verified here, then forwarded to the scraper.
class WebhooksController < ApplicationController
  def shopify
    expected = Base64.strict_encode64(OpenSSL::HMAC.digest("SHA256", ENV.fetch("SHOPIFY_WEBHOOK_SECRET"), request.raw_post))
    given = request.headers["X-Shopify-Hmac-Sha256"].to_s
    return render(json: { error: "bad signature" }, status: :unauthorized) unless ActiveSupport::SecurityUtils.secure_compare(expected, given)

    merchant = Merchant.find_by!(shop_url: request.headers["X-Shopify-Shop-Domain"])
    Upstream.post(:scraper, "/webhooks/products-update", { merchant_id: merchant.id, product: JSON.parse(request.raw_post) })
    render json: { ok: true }
  end
end
