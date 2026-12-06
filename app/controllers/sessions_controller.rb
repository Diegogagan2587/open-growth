class SessionsController < ApplicationController
  allow_unauthenticated_access only: %i[ new create ]
  rate_limit to: 10, within: 3.minutes, only: :create, with: -> { redirect_to new_session_url, alert: I18n.t("sessions.try_again_later") }

  def new
  end

  def create
    credentials = params.permit(:email_address, :password)

    if user = User.authenticate_by(credentials)
      start_new_session_for user
      flash[:notice] = t("sessions.signed_in")
      redirect_to after_authentication_url
    else
      email_address = credentials[:email_address].to_s
      redirect_to new_session_path,
        alert: t("sessions.invalid_credentials"),
        flash: { sign_in_email: (email_address.presence if email_address.bytesize <= 254) }
    end
  end

  def destroy
    terminate_session
    flash[:notice] = t("sessions.signed_out")
    redirect_to new_session_path
  end
end
