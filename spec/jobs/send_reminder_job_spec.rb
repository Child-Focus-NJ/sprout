require "rails_helper"

RSpec.describe SendReminderJob, type: :job do
  include_context "Mailchimp email provider"
  let(:volunteer) { create(:volunteer, first_name: "Jane", email: "jane@childfocusnj.org") }
  let(:template) do
    CommunicationTemplate.create!(
      name: "30-day nudge",
      subject: "Still there, {{first_name}}?",
      body: "Hi {{first_name}}, just checking in.",
      funnel_stage: :inquiry,
      trigger_type: :interval,
      interval_days: 30
    )
  end
  let(:reminder) do
    ScheduledReminder.create!(volunteer: volunteer, communication_template: template, scheduled_for: Time.current)
  end

  it "delivers the rendered template to the volunteer" do
    described_class.perform_now(reminder)

    expect(email_client).to have_received(:send_email).with(
      to: "jane@childfocusnj.org",
      subject: "Still there, Jane?",
      text_body: "Hi Jane, just checking in."
    ).once
  end

  it "records a Communication linked to the volunteer and template" do
    expect { described_class.perform_now(reminder) }.to change(Communication, :count).by(1)

    communication = Communication.last
    expect(communication.volunteer).to eq(volunteer)
    expect(communication.communication_template).to eq(template)
    expect(communication.subject).to eq("Still there, Jane?")
    expect(communication).to be_sent
  end

  it "marks the reminder sent" do
    described_class.perform_now(reminder)
    expect(reminder.reload).to be_sent
    expect(reminder.sent_at).to be_present
  end

  it "does nothing for a reminder that is no longer pending" do
    reminder.update!(status: :cancelled)

    expect { described_class.perform_now(reminder) }.not_to change(Communication, :count)
    expect(email_client).not_to have_received(:send_email)
  end

  it "does not send an already queued reminder when email is disabled" do
    ENV["SPROUT_EMAIL_MAILCHIMP_ENABLED"] = "false"
    reminder

    expect { described_class.perform_now(reminder) }.not_to change(Communication, :count)

    expect(reminder.reload).to be_pending
    expect(email_client).not_to have_received(:send_email)
  end

  it "does not resend a reminder accepted into the provider queue" do
    allow(email_client).to receive(:send_email).and_return({
      "status" => "queued", "external_id" => "queued-reminder",
      "to" => volunteer.email
    })

    2.times { described_class.perform_now(reminder) }

    expect(reminder.reload).to be_sent
    expect(Communication.last).to be_queued
    expect(Communication.last.sent_at).to be_nil
    expect(email_client).to have_received(:send_email).once
  end

  it "marks the reminder skipped and re-raises when delivery fails" do
    allow(email_client).to receive(:send_email)
      .and_raise(Mailchimp::TransactionalClient::ApiError)

    expect { described_class.perform_now(reminder) }
      .to raise_error(Email::MailchimpOutbound::Error)

    expect(reminder.reload).to be_skipped
    expect(reminder.skip_reason).to eq("Email could not be sent. Check Mailchimp configuration.")
    expect(Communication.last).to be_failed
  end
end
