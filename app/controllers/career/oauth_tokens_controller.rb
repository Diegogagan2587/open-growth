class Career::OauthTokensController < Doorkeeper::TokensController
  before_action :validate_resource, only: :create

  private

  def validate_resource
    return unless params.key?(:resource) && params[:resource] != Career::McpConfiguration.resource

    render json: { error: "invalid_target" }, status: :bad_request
  end
end
