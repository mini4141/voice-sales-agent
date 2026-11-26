class User < ApplicationRecord
  belongs_to :merchant
  has_secure_password

  before_validation { self.email = email.to_s.strip.downcase }
  validates :email, presence: true, uniqueness: true, format: { with: URI::MailTo::EMAIL_REGEXP }
  validates :password, length: { minimum: 8 }, allow_nil: true
end
