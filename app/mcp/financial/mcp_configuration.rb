module Financial::McpConfiguration
  READ = "finance:read"
  PROPOSE = "finance:reconciliation:propose"
  SCOPES = [ READ, PROPOSE ].freeze

  def self.origin
    Career::McpConfiguration.origin
  end

  def self.resource
    "#{origin}/mcp/finance"
  end

  def self.resource_metadata
    MCP::Server::OAuth::ProtectedResourceMetadata.new(
      resource: resource, authorization_servers: [ origin ], scopes_supported: SCOPES
    )
  end
end
