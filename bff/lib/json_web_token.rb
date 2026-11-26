module JsonWebToken
  ALGORITHM = "HS256".freeze
  TTL = 24.hours

  def self.secret
    ENV.fetch("JWT_SECRET") { Rails.env.production? ? raise("JWT_SECRET is required") : "test-jwt-secret" }
  end

  def self.encode(user)
    JWT.encode({ sub: user.id, mid: user.merchant_id, exp: TTL.from_now.to_i }, secret, ALGORITHM)
  end

  def self.decode(token)
    JWT.decode(token, secret, true, algorithm: ALGORITHM).first
  rescue JWT::DecodeError
    nil
  end
end
