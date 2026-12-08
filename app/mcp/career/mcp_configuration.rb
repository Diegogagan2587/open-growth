module Career::McpConfiguration
  PATH = "/mcp/career".freeze
  READ = "career:read".freeze
  WRITE = "career:write".freeze
  APPLICATION = "career:application".freeze
  APPLICATION_WRITE = "career:application:write".freeze
  PROFILE_SCOPES = [ APPLICATION, APPLICATION_WRITE ].freeze
  BASE_SCOPES = [ READ, WRITE ].freeze
  SCOPES = [ *BASE_SCOPES, *PROFILE_SCOPES ].freeze

  def self.profile_write_requires_read?(scopes)
    scopes.include?(APPLICATION_WRITE) && !scopes.include?(APPLICATION)
  end

  def self.origin
    ENV.fetch("OPEN_BUDGET_MCP_ORIGIN", "https://dashboard.dvloper-z.com")
  end

  def self.resource
    "#{origin}#{PATH}"
  end

  def self.resource_metadata
    MCP::Server::OAuth::ProtectedResourceMetadata.new(
      resource: resource, authorization_servers: [ origin ], scopes_supported: SCOPES
    )
  end
end
