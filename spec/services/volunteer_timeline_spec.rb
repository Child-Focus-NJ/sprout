# frozen_string_literal: true

require "rails_helper"

RSpec.describe VolunteerTimeline do
  let(:user) { create(:user, first_name: "Pat", last_name: "Admin") }
  let(:volunteer) { create(:volunteer) }

  describe ".entries_for" do
    it "merges notes, communications, and info session registrations" do
      session = create(:information_session, name: "Spring Orientation")
      travel_to(Time.zone.parse("2024-06-01 10:00")) do
        volunteer.add_staff_note!(content: "Called volunteer", user: user, note_type: :general)
      end
      volunteer.reload

      travel_to(Time.zone.parse("2024-06-03 12:00")) do
        volunteer.communications.create!(
          communication_type: :sms,
          body: "See you Saturday",
          sent_at: Time.current,
          sent_by_user: user,
          status: :delivered
        )
      end

      travel_to(Time.zone.parse("2024-06-02 09:00")) do
        SessionRegistration.create!(
          volunteer: volunteer,
          information_session: session,
          status: :registered
        )
      end

      entries = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_ALL)
      kinds = entries.map { |e| e[:kind] }
      expect(kinds).to include(:note, :sms, :info_session)

      texts = entries.map { |e| e[:text] }
      expect(texts).to include("Called volunteer", "See you Saturday",
                               a_string_matching(/\ARegistered – \w{3} \d{1,2} session \(Spring Orientation\)\z/))
    end

    it "includes scheduled reminders with reminder copy in the feed" do
      template = CommunicationTemplate.create!(
        name: "Nudge A",
        body: "Please follow up",
        funnel_stage: :inquiry
      )
      volunteer.scheduled_reminders.create!(
        communication_template: template,
        scheduled_for: Time.zone.parse("2024-07-01 09:00"),
        status: :pending
      )

      entries = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_ALL)
      reminder_entry = entries.find { |e| e[:kind] == :scheduled_reminder }
      expect(reminder_entry).to be_present
      expect(reminder_entry[:text]).to match(/scheduled reminder/i)
      expect(reminder_entry[:text]).to include("Nudge A")
    end

    it "returns newest-first ordering" do
      travel_to(Time.zone.parse("2024-01-10 10:00")) do
        volunteer.add_staff_note!(content: "Oldest", user: user, note_type: :general)
      end
      travel_to(Time.zone.parse("2024-01-12 10:00")) do
        volunteer.add_staff_note!(content: "Newest", user: user, note_type: :general)
      end

      entries = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_ALL)
      expect(entries.first[:text]).to eq("Newest")
      expect(entries.last[:text]).to eq("Oldest")
    end

    it "includes author byline for notes" do
      volunteer.add_staff_note!(content: "Follow up next week", user: user, note_type: :general)

      entry = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_ALL).find { |e| e[:kind] == :note }
      expect(entry[:byline]).to eq("Pat Admin")
    end

    it "when filter is notes, excludes non-note entries" do
      volunteer.add_staff_note!(content: "Manual note", user: user, note_type: :general)
      # Omit sent_by_user so Communication does not auto-create a second timeline note.
      volunteer.communications.create!(
        communication_type: :email,
        body: "Reminder",
        sent_at: Time.current,
        sent_by_user: nil,
        status: :sent
      )
      session = create(:information_session)
      SessionRegistration.create!(volunteer: volunteer, information_session: session, status: :registered)
      template = CommunicationTemplate.create!(
        name: "Timeline filter spec",
        body: "Body",
        funnel_stage: :inquiry
      )
      volunteer.scheduled_reminders.create!(
        communication_template: template,
        scheduled_for: 1.day.from_now,
        status: :pending
      )

      entries = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_NOTES)
      expect(entries.map { |e| e[:kind] }).to eq([ :note ])
      expect(entries.first[:text]).to eq("Manual note")
    end

    it "includes status changes with who made them" do
      travel_to(Time.zone.parse("2024-05-01 09:00")) do
        volunteer.change_status!(:application_eligible, user: user)
      end

      entry = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_ALL)
                             .find { |e| e[:kind] == :status_change }
      expect(entry[:text]).to eq("Inquiry → Application eligible")
      expect(entry[:byline]).to eq("Pat Admin")
      expect(entry[:time]).to eq(Time.zone.parse("2024-05-01 09:00"))
    end

    it "marks a reactivation with its own heading" do
      volunteer.change_status!(:deactivated, user: user)
      volunteer.reactivate!(user: user)

      entries = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_STATUS_CHANGES)
      headings = entries.to_h { |e| [ e[:text], e[:heading] ] }
      expect(headings).to eq("Deactivated → Inquiry" => "Reactivated", "Inquiry → Deactivated" => nil)
    end

    it "shows status changes with the statuses' current names" do
      volunteer.change_status!(:application_eligible, user: user)
      VolunteerStatus.find_by!(key: "application_eligible").update!(name: "Ready to apply")

      entry = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_STATUS_CHANGES).first
      expect(entry[:text]).to eq("Inquiry → Ready to apply")
    end

    it "shows an added status's name whatever its key looks like" do
      VolunteerStatus.create!(key: "Needs_ID", name: "Waiting on ID", position: 7)
      volunteer.change_status!("Needs_ID", user: user)

      entry = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_STATUS_CHANGES).first
      expect(entry[:text]).to eq("Inquiry → Waiting on ID")
    end

    it "when filter is status_changes, returns only status changes" do
      volunteer.add_staff_note!(content: "Manual note", user: user, note_type: :general)
      volunteer.change_status!(:application_eligible, user: user)
      volunteer.change_status!(:application_sent, user: user)

      entries = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_STATUS_CHANGES)
      expect(entries.map { |e| e[:kind] }).to eq([ :status_change, :status_change ])
    end

    it "uses each note's category as its heading" do
      no_show = NoteCategory.create!(key: "no_show", name: "No-show")
      volunteer.add_staff_note!(content: "Didn't come", user: user, note_category: no_show)
      volunteer.add_staff_note!(content: "Plain one", user: user)

      headings = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_ALL)
                                .select { |e| e[:kind] == :note }.to_h { |e| [ e[:text], e[:heading] ] }
      expect(headings).to eq("Didn't come" => "No-show", "Plain one" => "Note")
    end

    it "when filtered to a note category, returns only notes in it" do
      no_show = NoteCategory.create!(key: "no_show", name: "No-show")
      volunteer.add_staff_note!(content: "Didn't come", user: user, note_category: no_show)
      volunteer.add_staff_note!(content: "Plain one", user: user)
      volunteer.change_status!(:application_eligible, user: user)

      entries = described_class.entries_for(volunteer.reload, filter: described_class.note_category_filter(no_show))
      expect(entries.map { |e| e[:text] }).to eq([ "Didn't come" ])
    end

    it "shows what happened at each session" do
      session = create(:information_session, name: "Fall Orientation", scheduled_at: Time.zone.parse("2030-10-14 18:00"))
      SessionRegistration.create!(volunteer: volunteer, information_session: session, status: :no_show)

      entry = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_ALL)
                             .find { |e| e[:kind] == :info_session }
      expect(entry[:text]).to eq("No-show – Oct 14 session (Fall Orientation)")
    end

    it "treats blank filter like all activity" do
      volunteer.add_staff_note!(content: "Only a note", user: user, note_type: :general)
      volunteer.communications.create!(
        communication_type: :sms,
        body: "Hi",
        sent_at: Time.current,
        sent_by_user: user,
        status: :delivered
      )

      all_blank = described_class.entries_for(volunteer.reload, filter: "")
      all_explicit = described_class.entries_for(volunteer.reload, filter: VolunteerTimeline::FILTER_ALL)
      expect(all_blank.map { |e| e[:kind] }.sort).to eq(all_explicit.map { |e| e[:kind] }.sort)
    end
  end
end
