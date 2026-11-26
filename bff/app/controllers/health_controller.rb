class HealthController < ApplicationController
  def show
    render json: { status: "ok", service: "bff" }
  end
end
