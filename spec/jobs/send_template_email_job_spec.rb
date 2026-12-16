require "rails_helper"

RSpec.describe SendTemplateEmailJob, type: :job do
  include_context "Mailchimp email provider"

  let(:volunteer) { create(:volunteer, first_name: "Jane", email: "jane@childfocusnj.org") }
  let(:template) do
    CommunicationTemplate.create!(
      name: "Invite", subject: "Hi {{first_name}}", body: "Hello {{first_name}}",
      template_type: :email, funnel_stage: :inquiry, trigger_type: :manual, active: true
    )
  end
  let(:communication) { Email::TemplateDelivery.record!(volunteer: volunteer, template: template) }

  it "sends the recorded email and marks it sent" do
    described_class.perform_now(communication.id)

    expect(email_client).to have_received(:send_email).with(
      to: "jane@childfocusnj.org", subject: "Hi Jane", text_body: "Hello Jane"
    ).once

    expect(communication.reload.external_id).to eq("spec-email-id")
    expect(communication.reload).to be_sent
    expect(communication.sent_at).to be_present
  end

  it "does not send an email that is no longer pending" do
    communication.update!(status: :sent)

    described_class.perform_now(communication.id)

    expect(email_client).not_to have_received(:send_email)
  end

  it "skips an email another person has already claimed" do
    communication.update!(status: :sending)

    described_class.perform_now(communication.id)

    expect(email_client).not_to have_received(:send_email)
  end

  it "marks the email failed without sending if email was turned off after it was queued" do
    ENV["SPROUT_EMAIL_MAILCHIMP_ENABLED"] = "false"

    described_class.perform_now(communication.id)

    expect(email_client).not_to have_received(:send_email)
    expect(communication.reload).to be_failed
    expect(communication.error_message).to eq(Email::DISABLED_MESSAGE)
  end

  it "leaves the email as sending, not resent, if it went out but marking it sent failed" do
    allow(Communication).to receive(:find).with(communication.id).and_return(communication)
    allow(communication).to receive(:update!).and_raise(ActiveRecord::RecordInvalid)

    expect { described_class.perform_now(communication.id) }.to raise_error(ActiveRecord::RecordInvalid)
    described_class.perform_now(communication.id)

    expect(email_client).to have_received(:send_email).once
    expect(communication.reload).to be_sending
  end

  it "records queued emails without marking them sent prematurely" do
    allow(email_client).to receive(:send_email).and_return({
      "status" => "queued", "external_id" => "queued-email",
      "to" => volunteer.email
    })

    described_class.perform_now(communication.id)

    expect(communication.reload).to be_queued
    expect(communication.external_id).to eq("queued-email")
    expect(communication.sent_at).to be_nil
  end

  it "does not resend an email with an uncertain delivery result" do
    allow(email_client).to receive(:send_email)
      .and_raise(Mailchimp::TransactionalClient::UncertainDeliveryError)

    expect { described_class.perform_now(communication.id) }
      .to raise_error(Email::MailchimpOutbound::Error)

    described_class.perform_now(communication.id)

    expect(communication.reload).to be_sending
    expect(email_client).to have_received(:send_email).once
  end

  it "marks the email failed with reason when sending fails" do
    allow(email_client).to receive(:send_email)
      .and_raise(Mailchimp::TransactionalClient::ApiError)

    expect { described_class.perform_now(communication.id) }
      .to raise_error(Email::MailchimpOutbound::Error)

    expect(communication.reload).to be_failed
    expect(communication.error_message).to eq("Email could not be sent. Check Mailchimp configuration.")
  end
end
