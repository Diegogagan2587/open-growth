class OpenGrowthMcp::ServerController < ActionController::Metal
  TRANSPORT_LOCK = Mutex.new

  def self.transport
    TRANSPORT_LOCK.synchronize do
      @transport ||= build_transport
    end
  end

  def self.verify(secret)
    configuration = OpenGrowthMcp::Configuration
    token = Career::McpAccessPolicy.authenticate(secret, resource: configuration.resource)
    return unless token

    membership = AccountMembership.find_by(id: token.resource_owner_id)
    return unless membership

    scopes = token.scopes.to_a & configuration.scopes_for(membership)
    return if scopes.empty?

    MCP::Server::OAuth::AccessToken.new(token: secret, scopes: scopes, subject: membership.id.to_s,
      expires_at: token.expires_at.to_i, issuer: configuration.origin, audience: configuration.resource)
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

  def self.build_transport
    configuration = OpenGrowthMcp::Configuration
    tools = Career::McpTools.definitions + Financial::McpTools.definitions
    scopes_by_tool = tools.index_with { |tool| tool.to_h.fetch(:securitySchemes).first.fetch(:scopes) }
    server = MCP::Server.new(name: "Open Growth", version: "1.0.0", tools: tools)
    server.tools_list_handler do |_params, server_context:|
      auth = server_context.auth_info
      tools.select { |tool| scopes_by_tool.fetch(tool).all? { |scope| auth&.scope?(scope) } }
    end
    MCP::Server::Transports::StreamableHTTPTransport.new(server,
      stateless: true, enable_json_response: true, serve_subscriptions_listen: false,
      allowed_hosts: [ URI.parse(configuration.origin).host ], allowed_origins: [ configuration.origin ],
      max_request_bytes: 128.kilobytes, token_verifier: self, resource_metadata: configuration.resource_metadata)
  end
  private_class_method :build_transport

  private

  def respond_with_mcp
    status, headers, body = self.class.transport.handle_request(request)
    self.response = ActionDispatch::Response.create(status, headers.merge("cache-control" => "no-store"), body)
  end
end
