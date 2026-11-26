module Widget
  class WidgetController < BaseController
    def settings
      p = @merchant.effective_persona
      render json: { name: p["name"], tone: p["tone"], language: p["language"], shop: @merchant.name,
                     tts_provider: ENV.fetch("TTS_PROVIDER", "browser"),
                     greeting: p["language"] == "ja" ? "いらっしゃいませ！何をお探しですか？" : "Hi! I can help you find the right gear. What are you looking for?" }
    end

    def create_conversation
      res = Upstream.post(:conversation, "/conversations", { merchant_id: @merchant.id, persona: @merchant.effective_persona })
      render json: res, status: :created
    end

    def cart
      render json: Upstream.get(:conversation, "/conversations/#{conversation_id}/cart")
    end

    def add_to_cart
      render json: Upstream.post(:conversation, "/conversations/#{conversation_id}/cart",
                                 { product_id: params[:product_id].to_i, qty: params.fetch(:qty, 1).to_i })
    end

    def tts
      render json: Upstream.post(:conversation, "/tts", { text: params[:text].to_s, language: @merchant.effective_persona["language"] })
    end
  end
end
