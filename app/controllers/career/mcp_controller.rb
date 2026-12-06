class Career::McpController < ActionController::Metal
  TRANSPORT_LOCK = Mutex.new

  def self.transport
    TRANSPORT_LOCK.synchronize do
      configuration = Career::McpConfiguration
      @transport ||= MCP::Server::Transports::StreamableHTTPTransport.new(
        MCP::Server.new(name: "Open Budget Career", version: "1.0.0", tools: Career::McpTools.definitions),
        stateless: true, enable_json_response: true, serve_subscriptions_listen: false,
        allowed_hosts: [ URI.parse(configuration.origin).host ], allowed_origins: [ configuration.origin ],
        max_request_bytes: 128.kilobytes, token_verifier: self, resource_metadata: configuration.resource_metadata
      )
    end
  end

  def self.verify(secret)
    configuration = Career::McpConfiguration
    token = Career::McpAccessPolicy.authenticate(secret, resource: configuration.resource)
    return unless token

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
