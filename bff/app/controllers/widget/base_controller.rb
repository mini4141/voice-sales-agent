module Widget
  # Public, widget-key scoped API. The Origin header must be on the merchant allow-list
  # (rack-cors withholds CORS headers otherwise; this check also stops the request itself).
  class BaseController < ApplicationController
    before_action :load_merchant, :check_origin

    private

    def load_merchant
      @merchant = Merchant.find_by!(widget_key: params[:key])
    end

    def check_origin
      return if @merchant.origin_allowed?(request.headers["Origin"])
      render json: { error: "origin not allowed" }, status: :forbidden
    end

    def conversation_id
      id = params[:id].to_s
      raise ActiveRecord::RecordNotFound unless id.match?(/\A[0-9a-f-]{36}\z/) && Conversation.exists?(id: id, merchant_id: @merchant.id)
      id
    end
  end
end
