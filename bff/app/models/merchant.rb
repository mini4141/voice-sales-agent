class Merchant < ApplicationRecord
  encrypts :enc_shopify_token # encrypted at rest with the AR_ENC_* keys

  has_many :users, dependent: :destroy
  has_many :conversations

  before_validation { self.widget_key ||= "wk_#{SecureRandom.hex(10)}" }
  validates :name, presence: true
  validates :widget_key, uniqueness: true

  DEFAULT_PERSONA = { "name" => "Aki", "tone" => "friendly", "language" => "en" }.freeze

  def effective_persona
    DEFAULT_PERSONA.merge((persona || {}).slice("name", "tone", "language").compact_blank)
  end

  def origin_allowed?(origin)
    origin.blank? || allowed_origins.include?(origin)
  end
end
