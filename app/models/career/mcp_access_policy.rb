class Career::McpAccessPolicy
  def self.authenticate(bearer_token, resource:)
    token = Doorkeeper::AccessToken.by_token(bearer_token)
    if token&.accessible? && token.audience == resource && AccountMembership.exists?(token.resource_owner_id)
      return token
    end

    Career::McpAccessToken.authenticate(bearer_token, resource: resource)
  end
end
