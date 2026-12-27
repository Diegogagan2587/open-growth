class Financial::McpController < ActionController::Metal
  TRANSPORT_LOCK = Mutex.new

  def self.transport
    TRANSPORT_LOCK.synchronize do
      configuration = Financial::McpConfiguration
      @transport ||= MCP::Server::Transports::StreamableHTTPTransport.new(
        MCP::Server.new(name: "Open Growth Finance", version: "1.0.0", tools: Financial::McpTools.definitions),
        stateless: true, enable_json_response: true, serve_subscriptions_listen: false,
        allowed_hosts: [ URI.parse(configuration.origin).host ], allowed_origins: [ configuration.origin ],
        max_request_bytes: 128.kilobytes, token_verifier: self, resource_metadata: configuration.resource_metadata
      )
    end
  end

  def self.verify(secret)
    configuration = Financial::McpConfiguration
    token = Doorkeeper::AccessToken.by_token(secret)
    return unless token&.accessible? && token.audience == configuration.resource
    return unless (token.scopes.to_a - configuration::SCOPES).empty? && token.scopes.include?(configuration::READ)
    return unless AccountMembership.owners.exists?(token.resource_owner_id)

    MCP::Server::OAuth::AccessToken.new(
      token: secret, scopes: token.scopes.to_a, subject: token.resource_owner_id.to_s,
      expires_at: token.expires_at.to_i, issuer: configuration.origin, audience: configuration.resource
    )
  end

  def show
    respond_with_mcp
  end

  def create
    respond_with_mcp
  end

  def destroy
    respond_with_mcp
  end

  private

  def respond_with_mcp
    status, headers, body = self.class.transport.handle_request(request)
    self.response = ActionDispatch::Response.create(status, headers.merge("cache-control" => "no-store"), body)
  end
end
