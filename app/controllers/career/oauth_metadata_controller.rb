class Career::OauthMetadataController < ActionController::API
  def resource
    render json: Career::McpConfiguration.resource_metadata.to_h
  end

  def finance_resource
    render json: Financial::McpConfiguration.resource_metadata.to_h
  end

  def open_growth_resource
    render json: OpenGrowthMcp::Configuration.resource_metadata.to_h
  end

  def server
    origin = OpenGrowthMcp::Configuration.origin
    render json: {
      issuer: origin,
      authorization_endpoint: "#{origin}/oauth/authorize",
      token_endpoint: "#{origin}/oauth/token",
      revocation_endpoint: "#{origin}/oauth/revoke",
      scopes_supported: OpenGrowthMcp::Configuration::SCOPES,
      response_types_supported: [ "code" ],
      grant_types_supported: %w[authorization_code refresh_token],
      token_endpoint_auth_methods_supported: %w[none client_secret_basic client_secret_post],
      code_challenge_methods_supported: [ "S256" ]
    }
  end
end
