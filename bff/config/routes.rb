Rails.application.routes.draw do
  get "healthz" => "health#show"

  scope "/api" do
    post "auth/signup", to: "auth#signup"
    post "auth/login", to: "auth#login"
    post "auth/logout", to: "auth#logout"

    get "merchant", to: "merchants#show"
    patch "merchant", to: "merchants#update"
    post "merchant/crawl", to: "merchants#crawl"
    get "merchant/products", to: "products#index"

    get "analytics/funnel", to: "analytics#funnel"
    get "conversations", to: "conversations#index"
    get "conversations/:id", to: "conversations#show"

    post "webhooks/shopify", to: "webhooks#shopify"
  end

  # Widget-facing API: public, keyed by the widget key, CORS allow-listed per key.
  scope "/w/:key", module: "widget" do
    get "config", to: "widget#settings"
    post "conversations", to: "widget#create_conversation"
    post "conversations/:id/messages", to: "messages#create"
    get "cart/:id", to: "widget#cart"
    post "cart/:id", to: "widget#add_to_cart"
    post "tts", to: "widget#tts"
  end
end
