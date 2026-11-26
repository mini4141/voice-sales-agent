class ProductsController < ApplicationController
  before_action :authenticate!

  def index
    limit = params.fetch(:limit, 50).to_i.clamp(1, 200)
    offset = params.fetch(:offset, 0).to_i
    render json: Upstream.get(:recommender, "/products?merchant_id=#{current_merchant.id}&limit=#{limit}&offset=#{offset}")
  end
end
