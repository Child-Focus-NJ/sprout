require "rails_helper"

RSpec.describe "SystemManagement", type: :request do
  let(:admin) { create(:user, role: :admin) }
  let(:volunteer) { create(:volunteer, email: "sammy123@childfocusnj.org", first_name: "Samantha", last_name: "Ray") }

  before do
    login_as(admin, scope: :user)
    FileUtils.mkdir_p(Rails.root.join("tmp", "test_downloads"))
  end

  after do
    FileUtils.rm_f(Dir[Rails.root.join("tmp", "test_downloads", "*")])
  end

  describe "GET /system_management" do
    it "returns 200" do
      get system_management_path
      expect(response).to have_http_status(:ok)
    end

    it "shows reminder frequencies" do
      ReminderFrequency.create!(title: "Six Months")
      get system_management_path
      expect(response.body).to include("Six Months")
    end

    it "shows volunteer tags" do
      VolunteerTag.create!(title: "VIP")
      get system_management_path(tab: "tags")
      expect(response.body).to include("VIP")
    end

    it "shows employees excluding current admin" do
        other = create(:user, first_name: "Joel", last_name: "Savitz", role: :user)
        get system_management_path(tab: "employees")

        expect(response.body).to include("Joel Savitz")
        expect(response.body).not_to match(/<ul id="employee-list">.*#{admin.full_name}.*<\/ul>/m)
    end

    it "shows inquiry sources" do
      ReferralSource.create!(name: "Website")
      get system_management_path(tab: "referral_sources")
      expect(response.body).to include("Website")
    end

    it "uses tabs for the lookup sections" do
      get system_management_path
      expect(response.body).to include("Reminder Frequencies")
      expect(response.body).to include("Volunteer Tags")
      expect(response.body).to include("Employees")
      expect(response.body).to include("Inquiry Sources")
      expect(response.body).to include("Note Categories")
    end

    it "shows note categories, with Remove only on the ones admins added" do
      NoteCategory.create!(key: "no_show", name: "No-show")
      create(:note_category, name: "Phone call")

      get system_management_path(tab: "note_categories")

      rows = response.parsed_body.css("#note-category-list li").to_h do |row|
        [ row.at_css(".volunteer-name").text, row.css("a").map(&:text) ]
      end
      expect(rows).to eq("No-show" => [ "Edit" ], "Phone call" => [ "Edit", "Remove" ])
    end

    it "links to the usage report" do
      get system_management_path
      expect(response.body).to include("View Usage Report")
    end
  end

  describe "POST /system_management/import" do
    context "with a valid xlsx file" do
      it "imports volunteers and redirects with notice" do
        file = fixture_file_upload("volunteers.xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
        expect {
          post import_system_management_path, params: { file: file }
        }.to change(Volunteer, :count).by(1)

        expect(response).to redirect_to(system_management_path)
        follow_redirect!
        expect(response.body).to include("Import complete")
      end
    end

    context "with no file" do
      it "redirects with alert" do
        post import_system_management_path, params: { file: nil }
        expect(response).to redirect_to(system_management_path)
        follow_redirect!
        expect(response.body).to include("No file selected")
      end
    end
  end

  describe "POST /system_management/export_data" do
    it "offers every volunteer status in the export's Status filter, named as in the volunteer statuses table" do
      get system_management_path

      options = response.parsed_body.css("select[name='Status'] option").map { |option| [ option.text, option["value"] ] }
      expect(options).to eq([ [ "All Statuses", "" ], [ "Attended an Information Session", "Attended an Information Session" ],
                              *VolunteerStatus.names.map { |key, name| [ name, key ] } ])
    end

    it "exports volunteer data to Excel filtered by status and date range" do
      volunteer

      post export_data_system_management_path, params: {
        "Title" => "Attendees2024",
        "export format" => "Excel",
        "Status" => "Attended an Information Session",
        "Start Date" => "2024-01-01",
        "End Date" => "2026-12-31",
        commit: "Export Data"
      }

      expect(response).to have_http_status(:ok)
      expect(Rails.root.join("tmp", "test_downloads", "Attendees2024.xlsx")).to exist
    end

    it "includes the volunteer's data in the Excel file, with their current status even after attending a session" do
      volunteer.update!(first_session_attended_at: Date.new(2024, 6, 1), current_funnel_stage: :applied)
      session = create(:information_session, scheduled_at: 1.week.from_now)
      create(:session_registration, volunteer: volunteer, information_session: session)

      post export_data_system_management_path, params: {
        "Title" => "Attendees2024",
        "export format" => "Excel",
        "Status" => "Attended an Information Session",
        "Start Date" => "2024-01-01",
        "End Date" => "2026-12-31",
        commit: "Export Data"
      }

      xlsx_path = Rails.root.join("tmp", "test_downloads", "Attendees2024.xlsx")
      expect(xlsx_path).to exist

      workbook = Roo::Spreadsheet.open(xlsx_path.to_s)
      sheet_data = workbook.sheet(0).to_a.flatten
      expect(sheet_data).to include("Samantha Ray")
      expect(sheet_data).to include("sammy123@childfocusnj.org")
      expect(sheet_data).to include("Applied")
      expect(sheet_data).not_to include("Attended an Information Session")
    end

    it "exports volunteers registered for an info session by when they reached that status" do
      volunteer.update!(current_funnel_stage: :registered_for_info_session, inquiry_date: Date.new(2023, 1, 1),
                        stage_started_at: Date.new(2025, 6, 1))
      create(:volunteer, first_name: "Old", last_name: "Signup", current_funnel_stage: :registered_for_info_session,
                         inquiry_date: Date.new(2025, 6, 1), stage_started_at: Date.new(2023, 6, 1))

      post export_data_system_management_path, params: {
        "Title" => "Registered2025",
        "export format" => "Excel",
        "Status" => "registered_for_info_session",
        "Start Date" => "2025-01-01",
        "End Date" => "2025-12-31",
        commit: "Export Data"
      }

      sheet_data = Roo::Spreadsheet.open(Rails.root.join("tmp", "test_downloads", "Registered2025.xlsx").to_s).sheet(0).to_a.flatten
      expect(sheet_data).to include("Samantha Ray", "Registered for info session")
      expect(sheet_data).not_to include("Old Signup")
    end

    it "exports application eligible volunteers by when they reached that status" do
      volunteer.update!(current_funnel_stage: :application_eligible, inquiry_date: Date.new(2023, 1, 1),
                        stage_started_at: Date.new(2025, 6, 1))
      create(:volunteer, first_name: "Old", last_name: "Attendee", current_funnel_stage: :application_eligible,
                         inquiry_date: Date.new(2025, 6, 1), stage_started_at: Date.new(2023, 6, 1))

      post export_data_system_management_path, params: {
        "Title" => "Eligible2025",
        "export format" => "Excel",
        "Status" => "application_eligible",
        "Start Date" => "2025-01-01",
        "End Date" => "2025-12-31",
        commit: "Export Data"
      }

      sheet_data = Roo::Spreadsheet.open(Rails.root.join("tmp", "test_downloads", "Eligible2025.xlsx").to_s).sheet(0).to_a.flatten
      expect(sheet_data).to include("Samantha Ray")
      expect(sheet_data).not_to include("Old Attendee")
    end

    it "exports volunteers at a status added to the volunteer statuses table by when they reached it" do
      VolunteerStatus.create!(key: "on_hold", name: "Paused", position: 7)
      volunteer.update!(current_funnel_stage: :on_hold, inquiry_date: Date.new(2023, 1, 1), stage_started_at: Date.new(2025, 6, 1))
      create(:volunteer, first_name: "Still", last_name: "Inquiring", inquiry_date: Date.new(2025, 6, 1), stage_started_at: Date.new(2025, 6, 1))

      post export_data_system_management_path, params: {
        "Title" => "Paused2025",
        "export format" => "Excel",
        "Status" => "on_hold",
        "Start Date" => "2025-01-01",
        "End Date" => "2025-12-31",
        commit: "Export Data"
      }

      sheet_data = Roo::Spreadsheet.open(Rails.root.join("tmp", "test_downloads", "Paused2025.xlsx").to_s).sheet(0).to_a.flatten
      expect(sheet_data).to include("Samantha Ray", "Paused")
      expect(sheet_data).not_to include("Still Inquiring")
    end

    it "asks for a listed status instead of exporting everyone when the status is unknown" do
      post export_data_system_management_path, params: { "Title" => "Unknown", "export format" => "Excel", "Status" => "bogus" }

      expect(response).to redirect_to(system_management_path)
      expect(flash[:alert]).to eq("Choose a status from the list")
    end

    it "exports deactivated volunteers by when they became inactive" do
      volunteer.update!(current_funnel_stage: :deactivated, became_inactive_at: Date.new(2025, 6, 1))
      create(:volunteer, first_name: "Early", last_name: "Exit", current_funnel_stage: :deactivated,
                         became_inactive_at: Date.new(2023, 6, 1))

      post export_data_system_management_path, params: {
        "Title" => "Deactivated2025",
        "export format" => "Excel",
        "Status" => "deactivated",
        "Start Date" => "2025-01-01",
        "End Date" => "2025-12-31",
        commit: "Export Data"
      }

      sheet_data = Roo::Spreadsheet.open(Rails.root.join("tmp", "test_downloads", "Deactivated2025.xlsx").to_s).sheet(0).to_a.flatten
      expect(sheet_data).to include("Samantha Ray", "Deactivated")
      expect(sheet_data).not_to include("Early Exit")
    end

    it "redirects with an alert when Start Date is after End Date" do
      post export_data_system_management_path, params: {
        "Title" => "backwards-range",
        "export format" => "Excel",
        "Start Date" => "2026-12-31",
        "End Date" => "2024-01-01",
        commit: "Export Data"
      }

      expect(response).to redirect_to(system_management_path)
      follow_redirect!
      expect(response.body).to include("Start Date cannot be after End Date")
      expect(Rails.root.join("tmp", "test_downloads", "backwards-range.xlsx")).not_to exist
    end
  end

  describe "as a non-admin user" do
    before { login_as(create(:user), scope: :user) }

    it "cannot view the Admin tab" do
      get system_management_path

      expect(response).to redirect_to(root_path)
      follow_redirect!
      expect(response.body).to include("not authorized")
    end

    it "cannot export volunteer data" do
      volunteer

      post export_data_system_management_path, params: {
        "Title" => "Attendees2024",
        "export format" => "Excel",
        commit: "Export Data"
      }

      expect(response).to redirect_to(root_path)
      expect(Rails.root.join("tmp", "test_downloads", "Attendees2024.xlsx")).not_to exist
    end

    it "cannot import volunteer data" do
      file = fixture_file_upload("volunteers.xlsx", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")

      expect {
        post import_system_management_path, params: { file: file }
      }.not_to change(Volunteer, :count)

      expect(response).to redirect_to(root_path)
    end

    it "cannot manage employees, even to grant themselves admin" do
      me = create(:user)
      login_as(me, scope: :user)

      patch user_path(me), params: { first_name: me.first_name, last_name: me.last_name, email: me.email, role: "admin" }

      expect(response).to redirect_to(root_path)
      expect(me.reload).not_to be_admin
    end

    it "cannot manage note categories" do
      category = create(:note_category, name: "Phone call")

      expect { post note_categories_path, params: { name: "New" } }.not_to change(NoteCategory, :count)
      expect { patch note_category_path(category), params: { name: "Changed" } }.not_to change { category.reload.name }
      expect { delete note_category_path(category) }.not_to change(NoteCategory, :count)
      expect(response).to redirect_to(root_path)
    end

    it "cannot manage reminder frequencies, volunteer tags, or referral sources" do
      freq = ReminderFrequency.create!(title: "Six Months")
      tag = VolunteerTag.create!(title: "VIP")
      source = ReferralSource.create!(name: "Website")

      expect { post reminder_frequencies_path, params: { title: "New" } }.not_to change(ReminderFrequency, :count)
      expect { post volunteer_tags_path, params: { title: "New" } }.not_to change(VolunteerTag, :count)
      expect { post referral_sources_path, params: { name: "New" } }.not_to change(ReferralSource, :count)

      expect { patch reminder_frequency_path(freq), params: { title: "Changed" } }.not_to change { freq.reload.title }
      expect { patch volunteer_tag_path(tag), params: { title: "Changed" } }.not_to change { tag.reload.title }
      expect { patch referral_source_path(source), params: { name: "Changed" } }.not_to change { source.reload.name }

      expect(response).to redirect_to(root_path)
    end
  end
end

RSpec.describe "System management item updates", type: :request do
  let(:admin) { create(:user, role: :admin) }

  before { login_as(admin, scope: :user) }

  it "updates a reminder frequency" do
    freq = ReminderFrequency.create!(title: "Six Months")
    patch reminder_frequency_path(freq), params: { title: "Nine Months" }
    expect(freq.reload.title).to eq("Nine Months")
    expect(response).to redirect_to(system_management_path(tab: "frequencies"))
  end

  it "updates a volunteer tag" do
    tag = VolunteerTag.create!(title: "VIP")
    patch volunteer_tag_path(tag), params: { title: "Evening" }
    expect(tag.reload.title).to eq("Evening")
    expect(response).to redirect_to(system_management_path(tab: "tags"))
  end

  it "updates an employee" do
    other = create(:user, first_name: "Joel", last_name: "Savitz", role: :user)
    patch user_path(other), params: {
      first_name: "Joseph",
      last_name: "Savitz",
      email: other.email,
      role: "user"
    }
    expect(other.reload.first_name).to eq("Joseph")
    expect(response).to redirect_to(system_management_path(tab: "employees"))
  end

  it "deactivates an employee instead of deleting them, preserving their record" do
    other = create(:user, first_name: "Joel", last_name: "Savitz", role: :user)

    expect {
      patch user_path(other), params: {
        first_name: other.first_name, last_name: other.last_name, email: other.email, role: other.role, active: "0"
      }
    }.not_to change(User, :count)

    expect(other.reload).not_to be_active
    expect(response).to redirect_to(system_management_path(tab: "employees"))
  end

  it "reactivates a deactivated employee" do
    other = create(:user, :inactive, first_name: "Joel", last_name: "Savitz", role: :user)

    patch user_path(other), params: {
      first_name: other.first_name, last_name: other.last_name, email: other.email, role: other.role, active: "1"
    }

    expect(other.reload).to be_active
  end

  it "refuses to deactivate the last admin" do
    expect {
      patch user_path(admin), params: {
        first_name: admin.first_name, last_name: admin.last_name, email: admin.email, role: admin.role, active: "0"
      }
    }.not_to change { admin.reload.active }

    expect(response).to redirect_to(system_management_path(tab: "employees", edit_user_id: admin.id))
  end

  it "refuses to demote the last admin to user" do
    expect {
      patch user_path(admin), params: {
        first_name: admin.first_name, last_name: admin.last_name, email: admin.email, role: "user"
      }
    }.not_to change { admin.reload.role }
  end

  it "no longer exposes a way to delete an employee outright" do
    other = create(:user, role: :user)

    expect {
      delete "/users/#{other.id}"
    }.not_to change(User, :count)

    expect(response).to have_http_status(:not_found)
  end

  it "creates, updates, and removes a referral source" do
    expect {
      post referral_sources_path, params: { name: "Radio", active: "1" }
    }.to change(ReferralSource, :count).by(1)

    source = ReferralSource.find_by!(name: "Radio")
    patch referral_source_path(source), params: { name: "Radio Ad", active: "0" }
    expect(source.reload).to have_attributes(name: "Radio Ad", active: false)

    expect {
      delete referral_source_path(source)
    }.to change(ReferralSource, :count).by(-1)
  end

  it "creates, renames, and removes a note category" do
    expect {
      post note_categories_path, params: { name: "Phone call" }
    }.to change(NoteCategory, :count).by(1)

    category = NoteCategory.find_by!(name: "Phone call")
    patch note_category_path(category), params: { name: "Phone check-in" }
    expect(category.reload.name).to eq("Phone check-in")
    expect(response).to redirect_to(system_management_path(tab: "note_categories"))

    expect {
      delete note_category_path(category)
    }.to change(NoteCategory, :count).by(-1)
  end

  it "renames a built-in note category but won't remove it" do
    no_show = NoteCategory.create!(key: "no_show", name: "No-show")

    patch note_category_path(no_show), params: { name: "Missed session" }
    expect(no_show.reload).to have_attributes(name: "Missed session", key: "no_show")

    expect { delete note_category_path(no_show) }.not_to change(NoteCategory, :count)
    expect(flash[:alert]).to eq("Missed session is built in and can't be removed")
  end

  it "explains a duplicate or blank note category name" do
    create(:note_category, name: "Phone call")

    expect { post note_categories_path, params: { name: "Phone call" } }.not_to change(NoteCategory, :count)
    expect(flash[:alert]).to eq("Name has already been taken")

    category = create(:note_category, name: "Email")
    patch note_category_path(category), params: { name: "" }
    expect(response).to redirect_to(system_management_path(tab: "note_categories", edit_note_category_id: category.id))
    expect(category.reload.name).to eq("Email")
  end
end
