# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Volunteer status management", type: :request do
  include_context "Mailchimp email provider"
  let(:user) { create(:user) }
  let(:volunteer) { create(:volunteer, current_funnel_stage: :inquiry, email: "status-spec@childfocusnj.org") }

  before { login_as(user, scope: :user) }

  describe "PATCH /volunteers/:id/update_status" do
    it "changes status and redirects to the profile" do
      patch update_status_volunteer_path(volunteer), params: { status: "application_eligible" }

      expect(response).to redirect_to(volunteer_path(volunteer))
      follow_redirect!
      expect(response.body).to include("Application eligible")

      volunteer.reload
      expect(volunteer.application_eligible?).to be true
      expect(volunteer.status_changes.last.to_funnel_stage).to eq("Application eligible")
    end

    it "shows an error when the status isn't in the volunteer statuses table" do
      patch update_status_volunteer_path(volunteer), params: { status: "bogus" }

      expect(response).to redirect_to(volunteer_path(volunteer))
      expect(flash[:alert]).to eq("Volunteer status must exist")
    end

    it "offers a status added to the volunteer statuses table on the profile and the list, in its position" do
      VolunteerStatus.create!(key: "on_hold", name: "Paused", position: 1)
      names = [ "Inquiry", "Paused", "Registered for info session", "Application eligible", "Application sent", "Applied", "Deactivated" ]

      patch update_status_volunteer_path(volunteer), params: { status: "on_hold" }
      follow_redirect!

      expect(response.parsed_body.css("select#status option").map { |option| option.text.strip }).to eq(names)
      expect(response.parsed_body.at_css("select#status option[selected]")["value"]).to eq("on_hold")
      expect(response.body).to include("Inquiry → Paused")

      get volunteers_path(status: "on_hold")

      tabs = response.parsed_body.css("#volunteer-status-tabs a")
      expect(tabs.map { |tab| tab.children.first.text.strip }).to eq([ "All", *names ])
      expect(response.parsed_body.at_css("#volunteer-status-tabs a[aria-current='page']").text).to eq("Paused 1")
      expect(response.body).to include(volunteer.full_name)
    end
  end

  describe "PATCH /volunteers/:id" do
    it "updates editable volunteer profile fields" do
      patch volunteer_path(volunteer), params: {
        volunteer: {
          first_name: "Jamie",
          last_name: "Stone",
          email: "jamie.stone@childfocusnj.org",
          phone: "973-555-0123"
        }
      }

      expect(response).to redirect_to(volunteer_path(volunteer))
      volunteer.reload
      expect(volunteer.first_name).to eq("Jamie")
      expect(volunteer.last_name).to eq("Stone")
      expect(volunteer.email).to eq("jamie.stone@childfocusnj.org")
      expect(volunteer.phone).to eq("973-555-0123")
    end

    it "shows validation errors when profile fields are invalid" do
      patch volunteer_path(volunteer), params: {
        volunteer: {
          first_name: "",
          email: ""
        }
      }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.body).to include("can't be blank")
    end
  end

  describe "POST /volunteers/:id/send_application" do
    it "blocks duplicate sends when an application was already sent" do
      volunteer.update!(current_funnel_stage: :application_sent, application_sent_at: 1.day.ago)

      post send_application_volunteer_path(volunteer)

      expect(response).to redirect_to(volunteer_path(volunteer))
      expect(flash[:alert]).to match(/already sent/i)
    end

    it "sends when eligible and records sent time" do
      volunteer.update!(current_funnel_stage: :application_eligible, application_sent_at: nil)

      post send_application_volunteer_path(volunteer)

      expect(response).to redirect_to(volunteer_path(volunteer))
      volunteer.reload
      expect(volunteer.application_sent?).to be true
      expect(volunteer.application_sent_at).to be_present
    end
  end

  describe "PATCH /volunteers/:id/mark_submitted" do
    it "records submission and moves to applied" do
      volunteer.update!(current_funnel_stage: :application_sent, application_sent_at: 1.day.ago)

      patch mark_submitted_volunteer_path(volunteer)

      expect(response).to redirect_to(volunteer_path(volunteer))
      volunteer.reload
      expect(volunteer.applied?).to be true
      expect(volunteer.application_submitted_at).to be_present
    end
  end
end
