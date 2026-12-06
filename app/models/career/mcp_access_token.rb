require "digest"
require "securerandom"

module Career
  class McpAccessToken < ApplicationRecord
    TOKEN_PREFIX = "ob_mcp_"
    EXPIRES_IN = 90.days

    belongs_to :account_membership

    before_validation :prepare_token, on: :create

    validates :name, presence: true, length: { maximum: 80 }
    validates :token_digest, presence: true, uniqueness: true
    validates :token_prefix, :scopes, :audience, :expires_at, presence: true
    validate :scopes_are_supported

    scope :newest_first, -> { order(created_at: :desc, id: :desc) }

    attr_reader :plaintext_token

    def self.issue!(account_membership:, name:, scopes:, audience:)
      create!(
        account_membership: account_membership,
        name: name,
        scopes: normalize_scopes(scopes),
        audience: audience,
        expires_at: EXPIRES_IN.from_now
      )
    end

    def self.authenticate(plaintext_token, resource:)
      return if plaintext_token.blank?

      credential = find_by(token_digest: Digest::SHA256.hexdigest(plaintext_token))
      credential if credential&.usable_for?(resource: resource)
    end

    def scopes
      self[:scopes].to_s.split
    end

    def resource_owner_id
      account_membership_id
    end

    def usable_for?(resource:)
      revoked_at.nil? && expires_at.future? && audience == resource && account_membership.present?
    end

    def revoke!
      update!(revoked_at: Time.current) unless revoked_at.present?
    end

    def revoked?
      revoked_at.present?
    end

    def expired?
      expires_at <= Time.current
    end

    private

    def self.normalize_scopes(scopes)
      values = scopes.is_a?(String) ? scopes.split : Array(scopes)
      values.map(&:to_s).uniq.join(" ")
    end
    private_class_method :normalize_scopes

    def prepare_token
      self.expires_at ||= EXPIRES_IN.from_now
      return if token_digest.present?

      @plaintext_token = "#{TOKEN_PREFIX}#{SecureRandom.urlsafe_base64(32)}"
      self.token_digest = Digest::SHA256.hexdigest(@plaintext_token)
      self.token_prefix = @plaintext_token.first(16)
    end

    def scopes_are_supported
      scope_names = scopes
      supported_scopes = Career::McpConfiguration::SCOPES

      errors.add(:scopes, "must include career:read") unless scope_names.include?(Career::McpConfiguration::READ)
      errors.add(:scopes, "contain an unsupported value") if (scope_names - supported_scopes).any?
    end
  end
end
