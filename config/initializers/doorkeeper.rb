Doorkeeper.configure do
  orm :active_record
  base_controller "ApplicationController"

  resource_owner_authenticator do
    Current.user.account_memberships.find_by!(account: Current.account)
  end

  grant_flows %w[authorization_code]
  default_scopes :"career:read", :"career:write"
  optional_scopes :"career:application", :"career:application:write", :"finance:read", :"finance:reconciliation:propose"
  enforce_configured_scopes
  force_pkce
  pkce_code_challenge_methods %w[S256]
  authorization_code_expires_in 5.minutes
  access_token_expires_in 1.hour
  use_refresh_token

  hash_application_secrets
  hash_token_secrets
  access_token_methods :from_bearer_authorization
  allow_token_introspection false
  custom_access_token_attributes [ :audience ]

  force_ssl_in_redirect_uri ->(uri) { !uri.hostname.in?(%w[localhost 127.0.0.1 ::1]) }
  forbid_redirect_uri ->(uri) { !uri.is_a?(URI::HTTP) || uri.userinfo.present? }
end
