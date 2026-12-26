# Be sure to restart your server when you modify this file.

# Configure parameters to be partially matched (e.g. passw matches password) and filtered from the log file.
# Use this to limit dissemination of sensitive information.
# See the ActiveSupport::ParameterFilter documentation for supported notations and behaviors.
Rails.application.config.filter_parameters += [
  :passw, :email, :secret, :token, :_key, :crypt, :salt, :certificate, :otp, :ssn, :cvv, :cvc, :card_endings, /\Acode\z/, :code_verifier, :consent, :experience, :applicant_name, :phone, :reconciliation, /\Arows\z/, /\A(?:original_)?bank\z/, /\A(?:original_)?proposal\z/, /\Areference\z/, /\Aaudit\z/, /\Aparams\.arguments\z/
]
