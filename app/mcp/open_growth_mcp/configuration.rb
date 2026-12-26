module OpenGrowthMcp::Configuration
  SCOPES = (Career::McpConfiguration::SCOPES + Financial::McpConfiguration::SCOPES).freeze
  OWNER_SCOPES = (Career::McpConfiguration::PROFILE_SCOPES + Financial::McpConfiguration::SCOPES).freeze

  def self.origin
    ENV.fetch("OPEN_BUDGET_MCP_ORIGIN") do
      Rails.env.development? ? "http://localhost:#{ENV.fetch('PORT', 3000)}" : "https://dashboard.dvloper-z.com"
    end
  end

  def self.resource
    "#{origin}/mcp"
  end

  def self.resource_metadata
    MCP::Server::OAuth::ProtectedResourceMetadata.new(
      resource: resource, authorization_servers: [ origin ], scopes_supported: SCOPES
    )
  end

  def self.scopes_for(membership)
    membership.owner? ? SCOPES : SCOPES - OWNER_SCOPES
  end

  def self.scope_error(scopes, membership:)
    return "contain an unsupported value" if (scopes - SCOPES).any?
    return "require a household owner for Finance or the Career profile" if (scopes - scopes_for(membership)).any?

    career = Career::McpConfiguration
    finance = Financial::McpConfiguration
    if scopes.intersect?(career::SCOPES) && !scopes.include?(career::READ)
      return "must include career:read for Career access"
    end
    if scopes.include?(finance::PROPOSE) && !scopes.include?(finance::READ)
      return "must include finance:read for reconciliation drafts"
    end
    return "must include a read permission" unless scopes.intersect?([ career::READ, finance::READ ])
    return "must include profile read access to edit the profile" if career.profile_write_requires_read?(scopes)

    nil
  end
end
