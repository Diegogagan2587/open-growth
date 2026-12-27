class Career::OauthAuthorizationsController < Doorkeeper::AuthorizationsController
  CONSENT_PURPOSE = :career_oauth_consent

  layout "application"

  before_action :verify_consent, only: [ :create, :destroy ]
  before_action :validate_authorization_request
  helper_method :consent, :finance_authorization?, :open_growth_authorization?

  private

  def consent
    consent_verifier.generate(
      [ Current.session.id, current_resource_owner.id, pre_auth_params.to_h ],
      purpose: CONSENT_PURPOSE, expires_in: 10.minutes
    )
  end

  def verify_consent
    session_id, membership_id, @consent_params = consent_verifier.verified(params[:consent].to_s, purpose: CONSENT_PURPOSE)
    return if session_id == Current.session.id && membership_id == current_resource_owner.id

    render plain: "The account or session changed. Start the connection again.", status: :forbidden
  end

  def validate_authorization_request
    application = Doorkeeper::Application.find_by(uid: pre_auth_params[:client_id])
    configuration = Career::McpConfiguration
    scopes = pre_auth_params[:scope].to_s.split
    if scopes.intersect?(configuration::PROFILE_SCOPES) && !current_resource_owner.owner?
      return render plain: "Application access requires an account owner.", status: :forbidden
    end

    if configuration.profile_write_requires_read?(scopes)
      return render plain: "Profile editing requires profile read access.", status: :bad_request
    end

    finance = Financial::McpConfiguration
    if open_growth_authorization?
      error = OpenGrowthMcp::Configuration.scope_error(scopes, membership: current_resource_owner)
      if error || !application || (scopes - application.scopes.to_a).any?
        return render plain: "These permissions are not available for this client and household.", status: :forbidden
      end
    elsif finance_authorization?
      unless current_resource_owner.owner? && scopes.include?(finance::READ) &&
          (scopes - finance::SCOPES).empty? && application && (application.scopes.to_a - finance::SCOPES).empty? &&
          application.scopes.include?(finance::READ)
        return render plain: "Finance requires an owner and a registered Finance client.", status: :forbidden
      end
    elsif scopes.intersect?(finance::SCOPES) || application&.scopes&.include?(finance::READ)
      return render plain: "Finance scopes require the Finance resource.", status: :bad_request
    end

    resource = params[:resource]
    if resource && resource != pre_auth_params[:audience]
      return render plain: "Invalid OAuth resource.", status: :bad_request
    end

    if !application || !application.redirect_uri.split.include?(pre_auth_params[:redirect_uri])
      return render plain: "Unregistered OAuth client or callback.", status: :bad_request
    end

    if pre_auth_params[:code_challenge_method] != "S256" || !pre_auth_params[:code_challenge].to_s.match?(/\A[A-Za-z0-9_-]{43}\z/)
      render plain: "A valid S256 PKCE challenge is required.", status: :bad_request
    end
  end

  def pre_auth_params
    fields = @consent_params ? ActionController::Parameters.new(@consent_params).permit(*pre_auth_param_fields) : super
    resource = @consent_params ? @consent_params.fetch("audience") : params[:resource]
    resources = [ OpenGrowthMcp::Configuration.resource, Financial::McpConfiguration.resource ]
    audience = resources.include?(resource) ? resource : Career::McpConfiguration.resource
    fields.merge(audience: audience)
  end

  def finance_authorization?
    pre_auth_params[:audience] == Financial::McpConfiguration.resource
  end

  def open_growth_authorization?
    pre_auth_params[:audience] == OpenGrowthMcp::Configuration.resource
  end

  def consent_verifier
    Rails.application.message_verifier(CONSENT_PURPOSE)
  end
end
