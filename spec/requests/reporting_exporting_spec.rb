# frozen_string_literal: true

require "rails_helper"
require "stringio"

RSpec.describe "Reporting and exporting", type: :request do
  let(:user) { create(:user) }

  before do
    login_as(user, scope: :user)
  end

  around do |example|
    previous = ENV.delete("SPROUT_REPORT_MAX_LOOKBACK_YEARS")
    example.run
  ensure
    ENV["SPROUT_REPORT_MAX_LOOKBACK_YEARS"] = previous
  end

  def export_report(overrides = {})
    post export_report_reporting_exporting_index_path, params: {
      "y-axis" => "information session sign-ups",
      "Start Date" => "2026-02-01",
      "End Date" => "2026-04-30",
      "Title" => "test-report",
      "report format" => "PDF",
      commit: "Create Report"
    }.merge(overrides)
  end

  def pdf_reader
    PDF::Reader.new(StringIO.new(response.body))
  end

  def pdf_text
    pdf_reader.pages.map(&:text).join(" ")
  end

  def registration_at(time)
    information_session = create(:information_session)
    information_session.update_columns(scheduled_at: time)

    create(:session_registration, information_session: information_session)
  end

  describe "GET /reporting_exporting" do
    it "renders the reporting page and explains the optional end date" do
      get reporting_exporting_index_path

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Reporting")
      expect(response.body).to include("Leave blank")
    end
  end

  describe "POST /reporting_exporting/export_report" do
    it "returns a downloadable PDF" do
      export_report

      expect(response).to have_http_status(:ok)
      expect(response.media_type).to eq("application/pdf")
      expect(response.headers["Content-Disposition"]).to include("test-report.pdf")
      expect(response.body).to start_with("%PDF")
    end

    it "uses the current date when no end date is provided" do
      travel_to Time.zone.local(2026, 4, 30, 12) do
        registration_at(Time.zone.local(2026, 4, 30, 11))
        registration_at(Time.zone.local(2026, 5, 1, 10))

        export_report("End Date" => "")

        expect(response).to have_http_status(:ok)
        expect(pdf_text).to include("2026-02-01 to 2026-04-30")
        expect(pdf_text).to include("Total: 1")
      end
    end

    it "uses the current date when the end date parameter is omitted" do
      travel_to Time.zone.local(2026, 4, 30, 12) do
        post export_report_reporting_exporting_index_path, params: {
          "y-axis" => "applications",
          "Start Date" => "2026-02-01",
          "report format" => "PDF"
        }

        expect(response).to have_http_status(:ok)
        expect(pdf_text).to include("2026-02-01 to 2026-04-30")
      end
    end

    it "counts registrations rather than volunteer inquiries" do
      create(:volunteer, inquiry_date: Date.new(2026, 3, 1))

      registration_at(Time.zone.local(2026, 3, 1, 10))
      registration_at(Time.zone.local(2026, 4, 30, 18))
      registration_at(Time.zone.local(2026, 5, 1, 0))

      export_report

      expect(response).to have_http_status(:ok)
      expect(pdf_text).to include("Feb 1 - Apr 30, 2026: 2")
      expect(pdf_text).to include("Total: 2")
    end

    it "includes application submissions throughout the final day" do
      create(:volunteer, application_submitted_at: Time.zone.local(2026, 3, 1))
      create(:volunteer, application_submitted_at: Time.zone.local(2026, 4, 30, 23, 59))
      create(:volunteer, application_submitted_at: Time.zone.local(2026, 5, 1))

      export_report("y-axis" => "applications")

      expect(response).to have_http_status(:ok)
      expect(pdf_text).to include("Feb 1 - Apr 30, 2026: 2")
      expect(pdf_text).to include("Total: 2")
    end

    it "supports a same-day date range" do
      registration_at(Time.zone.local(2026, 4, 30, 18))

      export_report(
        "Start Date" => "2026-04-30",
        "End Date" => "2026-04-30"
      )

      expect(response).to have_http_status(:ok)
      expect(pdf_text).to include("Total: 1")
    end

    it "shows a clear error when the start date is missing" do
      export_report("Start Date" => "")

      expect(response).to redirect_to(reporting_exporting_index_path)
      expect(flash[:alert]).to eq("Enter a valid Start Date")
    end

    it "rejects an invalid start date" do
      export_report("Start Date" => "2026-02-30")

      expect(response).to redirect_to(reporting_exporting_index_path)
      expect(flash[:alert]).to eq("Enter a valid Start Date")
    end

    it "rejects an invalid end date instead of defaulting to today" do
      export_report("End Date" => "invalid")

      expect(response).to redirect_to(reporting_exporting_index_path)
      expect(flash[:alert]).to eq("Enter a valid End Date")
    end

    it "rejects an unsupported report type" do
      export_report("y-axis" => "invalid")

      expect(response).to redirect_to(reporting_exporting_index_path)
      expect(flash[:alert]).to eq("Select a valid report type")
    end

    it "rejects a start date after the end date" do
      export_report(
        "Start Date" => "2026-12-31",
        "End Date" => "2024-01-01"
      )

      expect(response).to redirect_to(reporting_exporting_index_path)
      expect(flash[:alert]).to eq("Start Date cannot be after End Date")
    end

    it "enforces the configured maximum lookback" do
      ENV["SPROUT_REPORT_MAX_LOOKBACK_YEARS"] = "5"

      travel_to Time.zone.local(2026, 12, 10) do
        export_report("Start Date" => "2021-12-09")

        expect(response).to redirect_to(reporting_exporting_index_path)
        expect(flash[:alert]).to include("5 years")
      end
    end

    it "accepts the exact maximum lookback boundary" do
      ENV["SPROUT_REPORT_MAX_LOOKBACK_YEARS"] = "5"

      travel_to Time.zone.local(2026, 12, 10) do
        export_report("Start Date" => "2021-12-10")

        expect(response).to have_http_status(:ok)
      end
    end

    it "rejects an invalid lookback configuration" do
      ENV["SPROUT_REPORT_MAX_LOOKBACK_YEARS"] = "invalid"

      export_report

      expect(response).to redirect_to(reporting_exporting_index_path)
      expect(flash[:alert]).to include("not configured correctly")
    end

    it "preserves date windows anchored to the requested start date" do
      registration_at(Time.zone.local(2024, 3, 1))
      registration_at(Time.zone.local(2026, 3, 1))
      registration_at(Time.zone.local(2026, 6, 1))

      export_report(
        "Start Date" => "2023-07-02",
        "End Date" => "2026-07-02"
      )

      expect(response).to have_http_status(:ok)
      expect(pdf_text).to include("Jul 2, 2023 - Jul 1, 2024: 1")
      expect(pdf_text).to include("Jul 2, 2024 - Jul 1, 2025: 0")
      expect(pdf_text).to include("Jul 2, 2025 - Jul 2, 2026: 2")
    end

    it "paginates large date ranges without losing the full labels" do
      export_report(
        "Start Date" => "2016-06-15",
        "End Date" => "2026-06-15"
      )

      expect(response).to have_http_status(:ok)
      expect(pdf_reader.pages.length).to be > 1
      expect(pdf_text).to include("Jun 15, 2016 - Jun 14, 2017")
      expect(pdf_text).to include("Jun 15, 2025 - Jun 15, 2026")
    end

    it "handles an extreme multi-decade range when no lookback is configured" do
      export_report(
        "Start Date" => "1926-01-01",
        "End Date" => "2026-01-01"
      )

      expect(response).to have_http_status(:ok)
      expect(pdf_reader.pages.length).to be > 1
    end

    it "handles reports with no matching records" do
      export_report

      expect(response).to have_http_status(:ok)
      expect(pdf_text).to include("Total: 0")
    end
  end
end
