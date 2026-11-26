class Message < ApplicationRecord
  belongs_to :conversation

  def readonly?
    !Rails.env.test?
  end
end
