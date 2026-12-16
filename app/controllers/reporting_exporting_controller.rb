class ReportingExportingController < ApplicationController
  REPORT_TYPES = [ "information session sign-ups", "applications" ].freeze

  def index
  end

  def export_report
    title = params["Title"].to_s.strip.presence || "report"
    y_axis = params["y-axis"]
    start_date = report_date(params["Start Date"])
    end_date = params["End Date"].blank? ? Date.current : report_date(params["End Date"])

    unless REPORT_TYPES.include?(y_axis)
      return redirect_to reporting_exporting_index_path, alert: "Select a valid report type"
    end

    unless start_date
      return redirect_to reporting_exporting_index_path, alert: "Enter a valid Start Date"
    end

    unless end_date
      return redirect_to reporting_exporting_index_path, alert: "Enter a valid End Date"
    end

    if start_date > end_date
      return redirect_to reporting_exporting_index_path, alert: "Start Date cannot be after End Date"
    end

    configured_limit = ENV["SPROUT_REPORT_MAX_LOOKBACK_YEARS"].presence

    if configured_limit
      years = Integer(configured_limit, exception: false)

      unless years && years.positive?
        return redirect_to reporting_exporting_index_path,
          alert: "Report lookback is not configured correctly. Contact your administrator."
      end

      earliest_date = Date.current - years.years

      if start_date < earliest_date
        return redirect_to reporting_exporting_index_path,
          alert: "Start Date cannot be more than #{years} years in the past"
      end
    end

    pdf = Reporting::PdfReport.new(
      title: title,
      report_type: y_axis,
      start_date: start_date,
      end_date: end_date
    )

    send_data pdf.render,
      filename: ActiveStorage::Filename.new("#{title}.pdf").sanitized,
      type: "application/pdf",
      disposition: "attachment"
  end

  private

  def report_date(value)
    return nil unless value.is_a?(String)
    return nil unless value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

    parse_iso_date(value)
  end
end
