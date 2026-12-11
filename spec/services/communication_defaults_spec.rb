# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Communication sending defaults" do
  {
    "SPROUT_SMS_MAILCHIMP_ENABLED" => Sms::MailchimpOutbound,
    "SPROUT_EMAIL_MAILCHIMP_ENABLED" => Email
  }.each do |env_key, service|
    context env_key do
      around do |example|
        previous = ENV.delete(env_key)
        example.run
      ensure
        ENV[env_key] = previous
      end

      it "enables sending by default in production" do
        allow(Rails.env).to receive(:production?).and_return(true)

        expect(service.sending_enabled?).to be true
      end

      it "disables sending by default in development and test" do
        allow(Rails.env).to receive(:production?).and_return(false)

        expect(service.sending_enabled?).to be false
      end

      it "allows sending to be explicitly disabled in production" do
        allow(Rails.env).to receive(:production?).and_return(true)
        ENV[env_key] = "false"

        expect(service.sending_enabled?).to be false
      end

      it "allows sending to be explicitly enabled outside production" do
        allow(Rails.env).to receive(:production?).and_return(false)
        ENV[env_key] = "true"

        expect(service.sending_enabled?).to be true
      end
    end
  end
end
