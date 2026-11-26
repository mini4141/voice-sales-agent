class MerchantsController < ApplicationController
  before_action :authenticate!

  # Aggregates the merchant row with live state from the scraper (crawl job) and recommender (catalogue size).
  def show
    m = current_merchant
    render json: merchant_json(m).merge(
      crawl: optional { Upstream.get(:scraper, "/merchants/#{m.id}/job") },
      catalogue: optional { Upstream.get(:recommender, "/products?merchant_id=#{m.id}&limit=1").slice("total", "indexed") }
    )
  end

  def update
    m = current_merchant
    attrs = params.permit(:name, :shop_url, persona: %i[name tone language], allowed_origins: []).to_h
    attrs[:enc_shopify_token] = params[:shopify_token] if params[:shopify_token].present?
    m.update!(attrs)
    render json: merchant_json(m)
  rescue ActiveRecord::RecordInvalid => e
    render json: { error: e.record.errors.full_messages.to_sentence }, status: :unprocessable_entity
  end

  def crawl
    m = current_merchant
    shopify = params[:source] == "shopify"
    return render(json: { error: "shop_url required" }, status: :unprocessable_entity) if m.shop_url.blank?
    return render(json: { error: "connect Shopify first" }, status: :unprocessable_entity) if shopify && m.enc_shopify_token.blank?

    job = Upstream.post(:scraper, "/jobs", { merchant_id: m.id, type: shopify ? "shopify" : "crawl", url: m.shop_url,
                                             token: (m.enc_shopify_token if shopify) })
    render json: job, status: :accepted
  end

  private

  def optional
    yield
  rescue Upstream::Error
    nil
  end
end
