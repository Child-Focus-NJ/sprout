# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Volunteers list search and status tabs", type: :request do
  let(:user) { create(:user) }
  let(:passaic) { create(:vicinage, name: "Passaic") }
  let(:union) { create(:vicinage, name: "Union") }
  let(:tabling) { create(:referral_source, name: "Tabling Event") }
  let(:idealist) { create(:referral_source, name: "Idealist") }

  let!(:harry) { create(:volunteer, first_name: "Harry", last_name: "Kane", current_funnel_stage: :inquiry, vicinage: union, referral_source: tabling, inquiry_date: Date.new(2026, 9, 1)) }
  let!(:hana) { create(:volunteer, first_name: "Hana", last_name: "Kimura", current_funnel_stage: :application_eligible, vicinage: union, referral_source: tabling, inquiry_date: Date.new(2026, 8, 15), first_session_attended_at: Date.new(2026, 8, 20)) }
  let!(:sofia) { create(:volunteer, first_name: "Sofia", last_name: "Reyes", current_funnel_stage: :inquiry, vicinage: passaic, referral_source: idealist, inquiry_date: Date.new(2026, 10, 1)) }

  before { login_as(user, scope: :user) }

  def listed_names
    response.parsed_body.css("#volunteer-list .volunteer-name").map { |node| node.text.strip }
  end

  # Each tab's text, e.g. "Inquiry 2", in the order shown
  def tabs
    response.parsed_body.css("#volunteer-status-tabs a").map { |tab| tab.text.squish }
  end

  def active_tab
    response.parsed_body.at_css("#volunteer-status-tabs a[aria-current='page']").text.squish
  end

  describe "GET /volunteers" do
    it "lists everyone alphabetically on the All tab" do
      get volunteers_path

      expect(listed_names).to eq([ "Hana Kimura", "Harry Kane", "Sofia Reyes" ])
      expect(active_tab).to eq("All 3")
    end

    it "shows a tab for every status with how many volunteers are in it" do
      get volunteers_path

      expect(tabs).to eq([ "All 3", "Inquiry 2", "Registered for info session 0", "Application eligible 1", "Application sent 0", "Applied 0", "Deactivated 0" ])
    end

    it "colors each status tab like that status's badge" do
      get volunteers_path

      tab_classes = response.parsed_body.css("#volunteer-status-tabs a").to_h { |tab| [ tab.text.squish.sub(/ \d+\z/, ""), tab["class"] ] }
      expect(tab_classes["Inquiry"]).to include("status-badge--inquiry")
      expect(tab_classes["Application eligible"]).to include("status-badge--application-eligible")
      expect(tab_classes["Applied"]).to include("status-badge--applied")
      expect(tab_classes["All"]).to include("volunteer-status-tab--all")
    end

    it "shows only that status when a tab is picked" do
      get volunteers_path, params: { status: "application_eligible" }

      expect(listed_names).to eq([ "Hana Kimura" ])
      expect(active_tab).to eq("Application eligible 1")
    end

    it "lists the Inquiry tab newest inquiry first, with each inquiry date" do
      get volunteers_path, params: { status: "inquiry" }

      expect(listed_names).to eq([ "Sofia Reyes", "Harry Kane" ])
      expect(active_tab).to eq("Inquiry 2")
      subtexts = response.parsed_body.css("#volunteer-list .volunteer-subtext").map(&:text)
      expect(subtexts[0]).to include("Inquired Oct 1, 2026")
      expect(subtexts[1]).to include("Inquired Sep 1, 2026")
    end

    it "keeps the other tabs alphabetical without inquiry dates" do
      get volunteers_path

      expect(listed_names).to eq([ "Hana Kimura", "Harry Kane", "Sofia Reyes" ])
      expect(response.body).not_to include("Inquired")
    end

    it "lists the Info Session tab newest sign-up first, with each session date and when they registered" do
      session = create(:information_session)
      session.update_column(:scheduled_at, Time.zone.local(2026, 12, 18, 18, 0))
      maya = create(:volunteer, first_name: "Maya", last_name: "Patel", current_funnel_stage: :registered_for_info_session)
      leo = create(:volunteer, first_name: "Leo", last_name: "Grant", current_funnel_stage: :registered_for_info_session)
      create(:volunteer, first_name: "Ava", last_name: "Brooks", current_funnel_stage: :registered_for_info_session)
      create(:session_registration, volunteer: maya, information_session: session, registered_at: Time.zone.local(2026, 12, 2, 9, 15))
      create(:session_registration, volunteer: leo, information_session: session, created_at: Time.zone.local(2026, 12, 5, 15, 42))

      get volunteers_path, params: { status: "registered_for_info_session" }

      expect(listed_names).to eq([ "Leo Grant", "Maya Patel", "Ava Brooks" ])
      subtexts = response.parsed_body.css("#volunteer-list .volunteer-subtext").map { |node| node.text.squish }
      expect(subtexts[0]).to include("Session Dec 18, 2026, 6:00 PM", "Registered Dec 5, 2026, 3:42 PM")
      expect(subtexts[1]).to include("Session Dec 18, 2026, 6:00 PM", "Registered Dec 2, 2026, 9:15 AM")
      expect(subtexts[2]).to include("No session booked")
    end

    it "shows the session someone is still registered for, not a cancelled registration or an inactive session" do
      kept = create(:information_session)
      kept.update_column(:scheduled_at, Time.zone.local(2026, 12, 18, 18, 0))
      dropped = create(:information_session)
      dropped.update_column(:scheduled_at, Time.zone.local(2026, 12, 11, 18, 0))
      inactive = create(:information_session)
      inactive.update_columns(scheduled_at: Time.zone.local(2026, 12, 14, 18, 0), active: false)
      ava = create(:volunteer, first_name: "Ava", last_name: "Brooks", current_funnel_stage: :registered_for_info_session)
      create(:session_registration, volunteer: ava, information_session: kept, registered_at: Time.zone.local(2026, 12, 1, 10, 0))
      create(:session_registration, volunteer: ava, information_session: dropped, status: :cancelled, registered_at: Time.zone.local(2026, 12, 4, 10, 0))
      create(:session_registration, volunteer: ava, information_session: inactive, registered_at: Time.zone.local(2026, 12, 6, 10, 0))

      get volunteers_path, params: { status: "registered_for_info_session" }

      subtext = response.parsed_body.at_css("#volunteer-list .volunteer-subtext").text.squish
      expect(subtext).to include("Session Dec 18, 2026, 6:00 PM", "Registered Dec 1, 2026, 10:00 AM")
      expect(subtext).not_to include("Dec 11", "Dec 14")
    end

    it "shows someone's upcoming session over a past one they're still registered for, and sorts by that sign-up" do
      travel_to(Time.zone.local(2026, 12, 10, 12, 0)) do
        past = create(:information_session)
        past.update_column(:scheduled_at, Time.zone.local(2026, 12, 4, 18, 0))
        upcoming = create(:information_session)
        upcoming.update_column(:scheduled_at, Time.zone.local(2026, 12, 18, 18, 0))
        ava = create(:volunteer, first_name: "Ava", last_name: "Brooks", current_funnel_stage: :registered_for_info_session)
        leo = create(:volunteer, first_name: "Leo", last_name: "Grant", current_funnel_stage: :registered_for_info_session)
        create(:session_registration, volunteer: ava, information_session: upcoming, registered_at: Time.zone.local(2026, 12, 1, 10, 0))
        create(:session_registration, volunteer: ava, information_session: past, registered_at: Time.zone.local(2026, 12, 3, 10, 0))
        create(:session_registration, volunteer: leo, information_session: upcoming, registered_at: Time.zone.local(2026, 12, 2, 10, 0))

        get volunteers_path, params: { status: "registered_for_info_session" }

        expect(listed_names).to eq([ "Leo Grant", "Ava Brooks" ])
        ava_subtext = response.parsed_body.css("#volunteer-list .volunteer-subtext")[1].text.squish
        expect(ava_subtext).to include("Session Dec 18, 2026, 6:00 PM", "Registered Dec 1, 2026, 10:00 AM")
        expect(ava_subtext).not_to include("Dec 4")
      end
    end

    it "searches by name, and the tab counts follow the search" do
      get volunteers_path, params: { q: "ha" }

      expect(listed_names).to eq([ "Hana Kimura", "Harry Kane" ])
      expect(tabs.first(4)).to eq([ "All 2", "Inquiry 1", "Registered for info session 0", "Application eligible 1" ])
    end

    it "combines the search with the status tab" do
      get volunteers_path, params: { q: "ha", status: "inquiry" }

      expect(listed_names).to eq([ "Harry Kane" ])
    end

    it "keeps the search when switching tabs, and the tab when searching" do
      get volunteers_path, params: { q: "ha", status: "inquiry" }
      page = response.parsed_body

      tab = ->(label) { page.css("#volunteer-status-tabs a").find { |link| link.text.squish.start_with?("#{label} ") } }
      expect(tab.call("Applied")["href"]).to eq(volunteers_path(q: "ha", status: "applied"))
      expect(tab.call("All")["href"]).to eq(volunteers_path(q: "ha"))
      expect(page.at_css("form.volunteer-search input[name='status']")["value"]).to eq("inquiry")
      expect(page.at_css("input#q")["value"]).to eq("ha")
    end

    it "filters by vicinage inside a tab, and the tab counts follow the vicinage" do
      get volunteers_path, params: { status: "inquiry", vicinage_id: union.id }

      expect(listed_names).to eq([ "Harry Kane" ])
      expect(tabs.first(4)).to eq([ "All 2", "Inquiry 1", "Registered for info session 0", "Application eligible 1" ])
      expect(response.parsed_body.at_css(".volunteer-filter-chip--vicinage").text).to include("Vicinage: Union")
    end

    it "combines the search, status tab and vicinage" do
      get volunteers_path, params: { q: "ha", status: "inquiry", vicinage_id: passaic.id }

      expect(listed_names).to be_empty
      expect(response.parsed_body.at_css(".volunteer-list-empty a")["href"]).to eq(volunteers_path(status: "inquiry"))
    end

    it "keeps the vicinage when switching tabs or searching" do
      get volunteers_path, params: { q: "ha", status: "inquiry", vicinage_id: union.id }
      page = response.parsed_body

      tab = ->(label) { page.css("#volunteer-status-tabs a").find { |link| link.text.squish.start_with?("#{label} ") } }
      expect(tab.call("Applied")["href"]).to eq(volunteers_path(q: "ha", vicinage_id: union.id, status: "applied"))
      expect(tab.call("All")["href"]).to eq(volunteers_path(q: "ha", vicinage_id: union.id))
      expect(page.at_css("form.volunteer-search input#vicinage_id_#{union.id}[checked]")).to be_present
    end

    it "counts the vicinage on the filter button and links the chip to the list without it" do
      get volunteers_path, params: { q: "ha", status: "inquiry", vicinage_id: union.id }
      page = response.parsed_body

      expect(page.at_css(".volunteer-filter-menu__badge").text.strip).to eq("1")
      expect(page.at_css('a[aria-label="Remove vicinage filter"]')["href"]).to eq(volunteers_path(q: "ha", status: "inquiry"))
    end

    it "has no filter badge or vicinage chip when no vicinage is picked" do
      get volunteers_path, params: { q: "ha", status: "inquiry" }

      expect(response.parsed_body.at_css(".volunteer-filter-menu__badge")).to be_nil
      expect(response.parsed_body.at_css("#volunteer-active-filters")).to be_nil
      expect(response.parsed_body.at_css("input#vicinage_id_all[checked]")).to be_present
    end

    it "filters by inquiry source inside a tab, and the tab counts follow the source" do
      get volunteers_path, params: { status: "inquiry", referral_source_id: tabling.id }

      expect(listed_names).to eq([ "Harry Kane" ])
      expect(tabs.first(4)).to eq([ "All 2", "Inquiry 1", "Registered for info session 0", "Application eligible 1" ])
      expect(response.parsed_body.at_css(".volunteer-filter-chip--source").text).to include("Inquiry source: Tabling Event")
    end

    it "offers the active inquiry sources in the filters, with Other last" do
      create(:referral_source, name: "Other")
      create(:referral_source, name: "Flyer", active: false)

      get volunteers_path

      options = response.parsed_body.css("input[name='referral_source_id']").map { |input| input.parent.text.squish }
      expect(options).to eq([ "All sources", "Idealist", "Tabling Event", "Other" ])
    end

    it "keeps the inquiry source when switching tabs or searching" do
      get volunteers_path, params: { status: "inquiry", referral_source_id: tabling.id }
      page = response.parsed_body

      tab = ->(label) { page.css("#volunteer-status-tabs a").find { |link| link.text.squish.start_with?("#{label} ") } }
      expect(tab.call("Applied")["href"]).to eq(volunteers_path(referral_source_id: tabling.id, status: "applied"))
      expect(page.at_css("form.volunteer-search input[name='referral_source_id'][value='#{tabling.id}'][checked]")).to be_present
    end

    it "counts the vicinage and inquiry source on the filter button, and each chip removes only its own" do
      get volunteers_path, params: { status: "inquiry", vicinage_id: union.id, referral_source_id: tabling.id }
      page = response.parsed_body

      expect(page.at_css(".volunteer-filter-menu__badge").text.strip).to eq("2")
      expect(page.at_css('a[aria-label="Remove vicinage filter"]')["href"]).to eq(volunteers_path(status: "inquiry", referral_source_id: tabling.id))
      expect(page.at_css('a[aria-label="Remove inquiry source filter"]')["href"]).to eq(volunteers_path(status: "inquiry", vicinage_id: union.id))
    end

    it "ignores a retired inquiry source instead of hiding everyone" do
      flyer = create(:referral_source, name: "Flyer", active: false)
      harry.update!(referral_source: flyer)

      get volunteers_path, params: { referral_source_id: flyer.id }

      expect(listed_names.size).to eq(3)
      expect(response.parsed_body.at_css("#volunteer-active-filters")).to be_nil
    end

    it "filters by when volunteers moved into their current status, and the tab counts follow the dates" do
      get volunteers_path, params: { status_from: "2026-08-25", status_to: "2026-09-30" }

      expect(listed_names).to eq([ "Harry Kane" ])
      expect(tabs.first(4)).to eq([ "All 1", "Inquiry 1", "Registered for info session 0", "Application eligible 0" ])
      expect(response.parsed_body.at_css(".volunteer-filter-chip--date").text.squish).to include("Status date: Aug 25, 2026 – Sep 30, 2026")
    end

    it "includes volunteers who moved on the from and to dates themselves" do
      get volunteers_path, params: { status_from: "2026-09-01", status_to: "2026-10-01" }

      expect(listed_names).to eq([ "Harry Kane", "Sofia Reyes" ])
    end

    it "filters with only a from date or only a to date" do
      get volunteers_path, params: { status_from: "2026-09-15" }
      expect(listed_names).to eq([ "Sofia Reyes" ])
      expect(response.parsed_body.at_css(".volunteer-filter-chip--date").text.squish).to include("Status date: from Sep 15, 2026")

      get volunteers_path, params: { status_to: "2026-08-31" }
      expect(listed_names).to eq([ "Hana Kimura" ])
      expect(response.parsed_body.at_css(".volunteer-filter-chip--date").text.squish).to include("Status date: until Aug 31, 2026")
    end

    it "counts the date range as one filter, and its chip removes only the dates" do
      get volunteers_path, params: { status: "inquiry", vicinage_id: union.id, status_from: "2026-08-01", status_to: "2026-09-30" }
      page = response.parsed_body

      expect(page.at_css(".volunteer-filter-menu__badge").text.strip).to eq("2")
      expect(page.at_css('a[aria-label="Remove status date filter"]')["href"]).to eq(volunteers_path(status: "inquiry", vicinage_id: union.id))
      expect(page.at_css('a[aria-label="Remove vicinage filter"]')["href"]).to eq(volunteers_path(status: "inquiry", status_from: "2026-08-01", status_to: "2026-09-30"))
    end

    it "keeps the dates when switching tabs or searching" do
      get volunteers_path, params: { status: "inquiry", status_from: "2026-08-01", status_to: "2026-09-30" }
      page = response.parsed_body

      tab = ->(label) { page.css("#volunteer-status-tabs a").find { |link| link.text.squish.start_with?("#{label} ") } }
      expect(tab.call("Applied")["href"]).to eq(volunteers_path(status_from: "2026-08-01", status_to: "2026-09-30", status: "applied"))
      expect(page.at_css("form.volunteer-search input#status_from")["value"]).to eq("2026-08-01")
      expect(page.at_css("form.volunteer-search input#status_to")["value"]).to eq("2026-09-30")
    end

    it "ignores dates that aren't real dates instead of hiding everyone" do
      get volunteers_path, params: { status_from: "not-a-date", status_to: "2026-02-30" }

      expect(listed_names.size).to eq(3)
      expect(response.parsed_body.at_css("#volunteer-active-filters")).to be_nil
    end

    it "still shows the vicinage on each volunteer that has one" do
      get volunteers_path

      expect(response.parsed_body.css("#volunteer-list .volunteer-subtext").map(&:text).join).to include("Passaic", "Union")
    end

    it "ignores an unknown status, vicinage or inquiry source instead of hiding everyone" do
      get volunteers_path, params: { status: "bogus", vicinage_id: "999999", referral_source_id: "999999" }

      expect(listed_names.size).to eq(3)
      expect(active_tab).to eq("All 3")
    end

    it "explains an empty search and offers to clear it" do
      get volunteers_path, params: { q: "nobody", status: "inquiry" }

      expect(listed_names).to be_empty
      expect(response.body).to include("No volunteers match your search.")
      expect(response.parsed_body.at_css(".volunteer-list-empty a")["href"]).to eq(volunteers_path(status: "inquiry"))
    end

    it "explains an empty status tab" do
      get volunteers_path, params: { status: "applied" }

      expect(listed_names).to be_empty
      expect(response.body).to include("No volunteers are at Applied right now.")
    end
  end

  describe "repeat no-shows" do
    let(:sessions) { create_list(:information_session, 3) }

    def miss_sessions(volunteer, *statuses)
      statuses.each_with_index do |status, index|
        create(:session_registration, volunteer: volunteer, information_session: sessions[index], status: status)
      end
    end

    def flag_for(name)
      row = response.parsed_body.css("#volunteer-list .volunteer-row").find { |node| node.at_css(".volunteer-name").text.strip == name }
      row.at_css(".missed-sessions-flag")&.text&.squish
    end

    before do
      miss_sessions(hana, :no_show, :rescheduled)
      miss_sessions(harry, :no_show, :no_show, :cancelled)
      miss_sessions(sofia, :cancelled, :attended)
    end

    it "flags volunteers who missed two or more sessions with what happened" do
      get volunteers_path, params: { status: "application_eligible" }
      expect(flag_for("Hana Kimura")).to eq("1 no-show · 1 reschedule")

      get volunteers_path, params: { status: "inquiry" }
      expect(flag_for("Harry Kane")).to eq("2 no-shows · 1 cancellation")
      expect(flag_for("Sofia Reyes")).to be_nil
    end

    it "shows only repeat no-shows when filtered, and the tab counts follow" do
      get volunteers_path, params: { repeat_no_shows: "1" }

      expect(listed_names).to eq([ "Hana Kimura", "Harry Kane" ])
      expect(tabs.first(4)).to eq([ "All 2", "Inquiry 1", "Registered for info session 0", "Application eligible 1" ])
      expect(response.parsed_body.at_css(".volunteer-filter-chip--no-shows").text.squish).to include("Repeat no-shows")
    end

    it "counts as one filter, and its chip removes only itself" do
      get volunteers_path, params: { status: "inquiry", vicinage_id: union.id, repeat_no_shows: "1" }
      page = response.parsed_body

      expect(page.at_css(".volunteer-filter-menu__badge").text.strip).to eq("2")
      expect(page.at_css('a[aria-label="Remove repeat no-shows filter"]')["href"]).to eq(volunteers_path(status: "inquiry", vicinage_id: union.id))
      expect(page.at_css("form.volunteer-search input#repeat_no_shows")["checked"]).to eq("checked")
    end

    it "keeps the filter when switching tabs and coming back from a profile" do
      get volunteers_path, params: { status: "inquiry", repeat_no_shows: "1" }
      applied_tab = response.parsed_body.css("#volunteer-status-tabs a").find { |link| link.text.squish.start_with?("Applied ") }
      expect(applied_tab["href"]).to eq(volunteers_path(repeat_no_shows: "1", status: "applied"))

      get volunteer_path(harry)
      expect(response.parsed_body.at_css("a.nav-back")["href"]).to eq(volunteers_path(status: "inquiry", repeat_no_shows: "1"))
    end

    it "ignores any other value instead of filtering" do
      get volunteers_path, params: { repeat_no_shows: "yes" }

      expect(listed_names.size).to eq(3)
      expect(response.parsed_body.at_css("#volunteer-active-filters")).to be_nil
    end
  end

  describe "Back to volunteers link on a profile" do
    def back_link_href
      response.parsed_body.at_css("a.nav-back")["href"]
    end

    it "returns to the tab, search, vicinage and inquiry source the list was showing" do
      get volunteers_path, params: { q: "ha", status: "inquiry", vicinage_id: union.id, referral_source_id: tabling.id }
      get volunteer_path(harry)

      expect(back_link_href).to eq(volunteers_path(q: "ha", status: "inquiry", vicinage_id: union.id, referral_source_id: tabling.id))
    end

    it "returns to the same status dates" do
      get volunteers_path, params: { status: "inquiry", status_from: "2026-09-01", status_to: "2026-09-30" }
      get volunteer_path(harry)

      expect(back_link_href).to eq(volunteers_path(status: "inquiry", status_from: "2026-09-01", status_to: "2026-09-30"))
    end

    it "still returns there after an action on the profile" do
      get volunteers_path, params: { status: "inquiry", vicinage_id: union.id }
      patch update_status_volunteer_path(harry), params: { status: "applied" }
      follow_redirect!

      expect(back_link_href).to eq(volunteers_path(status: "inquiry", vicinage_id: union.id))
    end

    it "goes to the plain list once the unfiltered list has been viewed" do
      get volunteers_path, params: { status: "inquiry" }
      get volunteers_path
      get volunteer_path(harry)

      expect(back_link_href).to eq(volunteers_path)
    end

    it "goes to the plain list when no list has been viewed" do
      get volunteer_path(harry)

      expect(back_link_href).to eq(volunteers_path)
    end

    it "leaves out an unknown status" do
      get volunteers_path, params: { q: "ha", status: "bogus" }
      get volunteer_path(harry)

      expect(back_link_href).to eq(volunteers_path(q: "ha"))
    end
  end

  describe "POST /volunteers/bulk_add_note from a tab" do
    it "returns to the same tab, search and vicinage" do
      post bulk_add_note_volunteers_path, params: {
        volunteer_ids: [ harry.id ],
        note: "Called about the next session",
        status: "inquiry",
        q: "ha",
        vicinage_id: union.id
      }

      expect(response).to redirect_to(volunteers_path(q: "ha", status: "inquiry", vicinage_id: union.id))
      expect(harry.reload.notes.last.content).to eq("Called about the next session")
    end

    it "keeps the search when the note is rejected" do
      post bulk_add_note_volunteers_path, params: { volunteer_ids: [ harry.id ], note: "", q: "kane" }

      expect(response).to redirect_to(volunteers_path(q: "kane"))
      expect(flash[:alert]).to eq("Content can't be blank")
    end
  end
end
