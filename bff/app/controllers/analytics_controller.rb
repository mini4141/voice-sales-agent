class AnalyticsController < ApplicationController
  before_action :authenticate!

  # Conversion funnel for the dashboard: conversations -> recommendation -> add-to-cart -> checkout.
  # Served by the (merchant_id, started_at) composite index.
  def funnel
    from = parse_time(params[:from]) || 30.days.ago
    to = parse_time(params[:to]) || Time.current
    scope = Conversation.where(merchant_id: current_merchant.id, started_at: from..to)
    total, with_rec, carted, checkout, avg_turns = scope.pick(
      Arel.sql("count(*)"),
      Arel.sql("count(*) FILTER (WHERE recommendations_shown > 0)"),
      Arel.sql("count(*) FILTER (WHERE add_to_cart > 0)"),
      Arel.sql("count(*) FILTER (WHERE checkout_started > 0)"),
      Arel.sql("coalesce(avg(turns), 0)")
    )
    top = scope.where.not(first_query: nil).group(:first_query).order(Arel.sql("count(*) DESC")).limit(5).count
    render json: {
      from: from, to: to,
      funnel: { conversations: total, with_recommendation: with_rec, add_to_cart: carted, checkout_started: checkout },
      avg_turns: avg_turns.to_f.round(2),
      top_queries: top.map { |q, n| { query: q, count: n } }
    }
  end

  private

  def parse_time(v)
    Time.zone.parse(v.to_s) if v.present?
  rescue ArgumentError
    nil
  end
end
