module Widget
  # Proxies the Go conversation service SSE stream to the browser.
  class MessagesController < BaseController
    include ActionController::Live

    def create
      id = conversation_id
      text = params[:text].to_s.strip
      return render(json: { error: "text required" }, status: :unprocessable_entity) if text.empty?

      response.headers["Content-Type"] = "text/event-stream"
      response.headers["Cache-Control"] = "no-cache"
      response.headers["X-Accel-Buffering"] = "no"
      Upstream.stream(:conversation, "/conversations/#{id}/messages", { text: text }) { |chunk| response.stream.write(chunk) }
    rescue Upstream::Error => e
      response.stream.write("event: error\ndata: #{({ error: e.message }).to_json}\n\n") if response.committed?
      render json: { error: e.message }, status: :bad_gateway unless response.committed?
    ensure
      response.stream.close
    end
  end
end
