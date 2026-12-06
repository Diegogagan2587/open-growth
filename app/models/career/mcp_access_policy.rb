class Career::McpAccessPolicy
  def self.authenticate(bearer_token, resource:)
    token = Doorkeeper::AccessToken.by_token(bearer_token)
    return unless token&.accessible? && token.audience == resource
    return unless AccountMembership.exists?(token.resource_owner_id)

    token
  end
end
