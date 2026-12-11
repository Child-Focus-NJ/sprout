# frozen_string_literal: true

require "rails_helper"



RSpec.describe "Information Sessions", type: :request do
  let(:user) { create(:user) }
  let(:information_session) { create(:information_session) }

  before { login_as(user, scope: :user) }

  describe "GET /information_sessions" do
    it "returns a successful response" do
      get information_sessions_path
      expect(response).to be_successful
    end

    it "includes the information session in the list" do
      information_session
      get information_sessions_path
      expect(response.body).to include(information_session.name)
    end

    it "shows how many volunteers are currently registered against capacity" do
      create(:session_registration, information_session: information_session, status: :registered)
      create(:session_registration, information_session: information_session, status: :attended)
      create(:session_registration, information_session: information_session, status: :cancelled)
      create(:session_registration, information_session: information_session, status: :rescheduled)

      get information_sessions_path

      expect(response.body.scan(information_session.name).size).to eq(1)
      expect(response.body).to include("2/#{information_session.capacity} registered")
    end

    it "omits capacity from the registration summary when the session has none" do
      information_session.update!(capacity: nil)
      create(:session_registration, information_session: information_session, status: :registered)
      create(:session_registration, information_session: information_session, status: :attended)

      get information_sessions_path

      expect(response.body).to include("2 registered")
      expect(response.body).not_to include("2/ registered")
    end

    context "with date filters" do
      it "filters by start_date" do
        information_session
        get information_sessions_path, params: { start_date: 1.week.ago.strftime("%m/%d/%y") }
        expect(response).to be_successful
      end

      it "filters by end_date" do
        information_session
        get information_sessions_path, params: { end_date: 1.month.from_now.strftime("%m/%d/%y") }
        expect(response).to be_successful
      end
    end

    context "with upcoming and past tabs" do
      let!(:upcoming_session) { create(:information_session, name: "Future Orientation") }
      let!(:past_session) do
        build(:information_session, name: "Old Orientation", scheduled_at: 3.days.ago).tap do |session|
          session.save!(validate: false)
        end
      end

      it "defaults to upcoming sessions" do
        get information_sessions_path

        expect(response.body).to include("Upcoming Info Sessions", "Past Info Sessions", upcoming_session.name)
        expect(response.body).not_to include(past_session.name)
      end

      it "shows past sessions on the past tab and moves a finished session there" do
        finished = build(:information_session, name: "Just Finished", scheduled_at: 1.minute.ago)
        finished.save!(validate: false)

        get information_sessions_path
        expect(response.body).not_to include(finished.name)

        get information_sessions_path, params: { tab: "past" }
        expect(response.body).to include(past_session.name, finished.name)
        expect(response.body).not_to include(upcoming_session.name)
      end

      it "keeps the past tab when a date filter is applied" do
        get information_sessions_path, params: { tab: "past", start_date: 1.week.ago.strftime("%m/%d/%y") }
        expect(response.body).to include(past_session.name)
        expect(response.body).not_to include(upcoming_session.name)
        expect(response.body).to include('value="past"')
      end

      it "still honors the legacy Past filter" do
        get information_sessions_path, params: { upcoming_past: "Past" }
        expect(response.body).to include(past_session.name)
        expect(response.body).not_to include(upcoming_session.name)
      end
    end

    context "with location filter" do
      it "filters by location" do
        get information_sessions_path, params: { location: "415 Hamburg Turnpike" }
        expect(response).to be_successful
      end
    end
  end

  describe "GET /information_sessions/new" do
    it "returns a successful response" do
      get new_information_session_path
      expect(response).to be_successful
    end
  end

  describe "POST /information_sessions" do
    context "with valid params" do
      let(:valid_params) do
        {
          information_session: {
            name: "Spring Info Session",
            scheduled_at: 1.week.from_now.strftime("%Y-%m-%dT%H:%M"),
            location: "415 Hamburg Turnpike",
            capacity: 10
          }
        }
      end

      it "creates a new information session" do
        expect do
          post information_sessions_path, params: valid_params
        end.to change(InformationSession, :count).by(1)
      end

      it "redirects to the index" do
        post information_sessions_path, params: valid_params
        expect(response).to redirect_to(information_sessions_path)
      end

      it "sets the flash notice" do
        post information_sessions_path, params: valid_params
        expect(flash[:notice]).to eq("Information session was successfully created.")
      end

      it "assigns created_by_user to the current user" do
        post information_sessions_path, params: valid_params
        expect(InformationSession.last.created_by_user).to eq(user)
      end
    end

    context "with invalid params" do
      let(:invalid_params) do
        {
          information_session: {
            name: "Bad Session",
            scheduled_at: nil,
            location: "415 Hamburg Turnpike",
            capacity: 10
          }
        }
      end

      it "does not create a session" do
        expect do
          post information_sessions_path, params: invalid_params
        end.not_to change(InformationSession, :count)
      end

      it "renders the new template" do
        post information_sessions_path, params: invalid_params
        expect(response).to be_unprocessable
      end
    end

    context "with a Zoom session" do
      let(:zoom_params) do
        {
          information_session: {
            name: "Virtual Session",
            scheduled_at: 1.week.from_now.strftime("%Y-%m-%dT%H:%M"),
            location: "Zoom",
            zoom_link: "https://zoom.us/j/123456",
            capacity: 10
          }
        }
      end

      it "creates a virtual session with a zoom link" do
        post information_sessions_path, params: zoom_params
        session = InformationSession.last
        expect(session.zoom_link).to eq("https://zoom.us/j/123456")
        expect(session.session_type).to eq("virtual")
      end
    end
  end

  describe "GET /information_sessions/:id/edit" do
    it "returns a successful response" do
      get edit_information_session_path(information_session)
      expect(response).to be_successful
    end
  end

  describe "PATCH /information_sessions/:id" do
    context "with valid params" do
      it "updates the session" do
        patch information_session_path(information_session), params: {
          information_session: { name: "Updated Name" }
        }
        expect(information_session.reload.name).to eq("Updated Name")
      end

      it "redirects to the edit page" do
        patch information_session_path(information_session), params: {
          information_session: { name: "Updated Name" }
        }
        expect(response).to redirect_to(edit_information_session_path(information_session))
      end
    end

    context "with invalid params" do
      it "renders the edit template" do
        patch information_session_path(information_session), params: {
          information_session: { location: "Invalid Location" }
        }
        expect(response).to be_unprocessable
      end
    end
  end

  describe "DELETE /information_sessions/:id" do
    it "destroys the session" do
      information_session
      expect do
        delete information_session_path(information_session)
      end.to change(InformationSession, :count).by(-1)
    end

    it "redirects to the index" do
      delete information_session_path(information_session)
      expect(response).to redirect_to(information_sessions_path)
    end

    it "sets the flash notice" do
      delete information_session_path(information_session)
      expect(flash[:notice]).to eq("Information session was successfully deleted.")
    end

    it "moves volunteers registered for the deleted session back to inquiry" do
      volunteer = create(:volunteer)
      SessionRegistration.create!(volunteer: volunteer, information_session: information_session, status: :registered)
      expect(volunteer.reload).to be_registered_for_info_session

      delete information_session_path(information_session)

      expect(volunteer.reload).to be_inquiry
      expect(volunteer.status_changes.last).to have_attributes(
        from_funnel_stage: "Registered for info session", to_funnel_stage: "Inquiry", user_id: user.id
      )
    end

    it "keeps volunteers registered when they have another upcoming session" do
      volunteer = create(:volunteer)
      other = create(:information_session, scheduled_at: 2.weeks.from_now)
      SessionRegistration.create!(volunteer: volunteer, information_session: information_session, status: :registered)
      SessionRegistration.create!(volunteer: volunteer, information_session: other, status: :registered)

      delete information_session_path(information_session)

      expect(volunteer.reload).to be_registered_for_info_session
    end
  end

  describe "DELETE /information_sessions/:id/remove_attendee/:volunteer_id" do
    let(:volunteer) { create(:volunteer) }

    before do
      information_session.volunteers << volunteer
    end

    it "removes the volunteer from the session" do
      delete remove_attendee_information_session_path(information_session, volunteer)
      expect(information_session.reload.volunteers).not_to include(volunteer)
    end

    it "redirects to the edit page" do
      delete remove_attendee_information_session_path(information_session, volunteer)
      expect(response).to redirect_to(edit_information_session_path(information_session))
    end

    it "sets a flash notice with the volunteer's name" do
      delete remove_attendee_information_session_path(information_session, volunteer)
      expect(flash[:notice]).to include(volunteer.full_name)
    end

    it "moves a registered volunteer back to inquiry when they have no other upcoming session" do
      expect(volunteer.reload).to be_registered_for_info_session

      delete remove_attendee_information_session_path(information_session, volunteer)

      expect(volunteer.reload).to be_inquiry
      expect(volunteer.status_changes.last).to have_attributes(
        from_funnel_stage: "Registered for info session", to_funnel_stage: "Inquiry", user_id: user.id
      )
    end

    it "keeps a volunteer registered when they still have another upcoming session" do
      other = create(:information_session, scheduled_at: 2.weeks.from_now)
      SessionRegistration.create!(volunteer: volunteer, information_session: other, status: :registered)

      delete remove_attendee_information_session_path(information_session, volunteer)

      expect(volunteer.reload).to be_registered_for_info_session
    end
  end

  describe "GET /information_sessions/:id" do
    def past_session
      build(:information_session, name: "October Orientation", scheduled_at: 2.days.ago).tap do |session|
        session.save!(validate: false)
      end
    end

    it "shows everyone who registered, with a session outcome and their current Sprout status" do
      session = past_session
      attended = create(:volunteer, first_name: "Amy", last_name: "Ng", current_funnel_stage: :application_eligible)
      rescheduled = create(:volunteer, first_name: "Bea", last_name: "Cole", current_funnel_stage: :inquiry)
      no_show = create(:volunteer, first_name: "Cara", last_name: "Diaz", current_funnel_stage: :inquiry)
      cancelled = create(:volunteer, first_name: "Dee", last_name: "Ellis", current_funnel_stage: :deactivated)

      create(:session_registration, information_session: session, volunteer: attended, status: :attended)
      create(:session_registration, information_session: session, volunteer: rescheduled, status: :rescheduled)
      create(:session_registration, information_session: session, volunteer: no_show, status: :no_show)
      create(:session_registration, information_session: session, volunteer: cancelled, status: :cancelled)

      get information_session_path(session)

      expect(response).to be_successful
      [ attended, rescheduled, no_show, cancelled ].each do |volunteer|
        expect(response.body).to include(volunteer.full_name)
      end
      expect(response.body).to include(
        "status-badge--outcome-attended",
        "status-badge--outcome-rescheduled",
        "status-badge--outcome-no-show",
        "status-badge--outcome-cancelled",
        "Attended",
        "Rescheduled",
        "No-Show",
        "Cancelled",
        "Application eligible",
        "Deactivated"
      )
    end

    it "follows later changes to the session record and the volunteer status" do
      session = past_session
      volunteer = create(:volunteer, current_funnel_stage: :inquiry)
      registration = create(:session_registration, information_session: session, volunteer: volunteer, status: :registered)

      get information_session_path(session)
      expect(response.body).to include("status-badge--outcome-registered", "Inquiry")

      registration.update!(status: :no_show)
      volunteer.update!(current_funnel_stage: :deactivated)

      get information_session_path(session)
      expect(response.body).to include("status-badge--outcome-no-show", "Deactivated")
      expect(response.body).not_to include("status-badge--outcome-registered")
    end

    it "lists volunteers registered for an upcoming session, including people who rescheduled into it" do
      staying = create(:volunteer, first_name: "Amy", last_name: "Ng")
      moved_in = create(:volunteer, first_name: "Bea", last_name: "Cole")
      moved_away = create(:volunteer, first_name: "Cara", last_name: "Diaz")
      cancelled = create(:volunteer, first_name: "Dee", last_name: "Ellis")

      create(:session_registration, information_session: information_session, volunteer: staying, status: :registered)
      create(:session_registration, information_session: information_session, volunteer: moved_in, status: :registered)
      create(:session_registration, information_session: information_session, volunteer: moved_away, status: :rescheduled)
      create(:session_registration, information_session: information_session, volunteer: cancelled, status: :cancelled)

      get information_session_path(information_session)

      expect(response).to be_successful
      expect(response.body).to include(staying.full_name, moved_in.email)
      expect(response.body).to include(moved_in.full_name)
      expect(response.body).not_to include(moved_away.full_name, cancelled.full_name)
      expect(response.body.index(moved_in.full_name)).to be < response.body.index(staying.full_name)
    end

    it "links both past and upcoming session names to their show pages" do
      session = past_session
      upcoming = create(:information_session, name: "Future Orientation")

      get information_sessions_path(tab: "past")
      expect(response.body).to include(%(href="#{information_session_path(session, tab: "past")}"))

      get information_sessions_path(tab: "upcoming")
      expect(response.body).to include(%(href="#{information_session_path(upcoming, tab: "upcoming")}"))
    end
  end
end
