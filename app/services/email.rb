# frozen_string_literal: true

module Email
  ENABLED_ENV_KEY = "SPROUT_EMAIL_MAILCHIMP_ENABLED"
  DISABLED_MESSAGE = "Email sending is not enabled. Contact your administrator."

  # Enabled by default in production. Other environments must opt in.
  # An explicit environment variable overrides the default.
  def self.sending_enabled?
    ActiveModel::Type::Boolean.new.cast(ENV.fetch(ENABLED_ENV_KEY, Rails.env.production?))
  end
end
