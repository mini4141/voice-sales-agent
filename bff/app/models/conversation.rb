# Rows are created and updated by the Go conversation service; the BFF only reads them.
class Conversation < ApplicationRecord
  belongs_to :merchant
  has_many :messages, -> { order(:id) }

  def readonly?
    !Rails.env.test? # specs insert fixtures directly
  end
end
