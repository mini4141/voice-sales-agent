class ConversationsController < ApplicationController
  before_action :authenticate!

  COLUMNS = %i[id started_at turns recommendations_shown add_to_cart checkout_started first_query].freeze

  def index
    rows = current_merchant.conversations.order(started_at: :desc).limit(25).select(*COLUMNS)
    render json: { conversations: rows.map { |c| c.slice(*COLUMNS) } }
  end

  # Merchant-scoped: another merchant's conversation id is a 404, not a leak.
  def show
    c = current_merchant.conversations.find(params[:id])
    render json: c.slice(*COLUMNS).merge(
      messages: c.messages.map { |m| { role: m.role, content: m.content, tool_calls: m.tool_calls, at: m.at } }
    )
  end
end
