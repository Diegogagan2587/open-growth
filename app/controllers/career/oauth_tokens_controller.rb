class Career::OauthTokensController < Doorkeeper::TokensController
  before_action :validate_resource, only: :create

  private

  def validate_resource
    return unless params.key?(:resource)

    grant = case params[:grant_type]
    when "authorization_code" then Doorkeeper::AccessGrant.by_token(params[:code])
    when "refresh_token" then Doorkeeper::AccessToken.by_refresh_token(params[:refresh_token])
    end
    return if grant && params[:resource] == grant.audience

    render json: { error: "invalid_target" }, status: :bad_request
  end
end
