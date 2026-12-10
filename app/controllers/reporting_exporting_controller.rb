class ReportingExportingController < ApplicationController
  REPORT_TYPES = [ "information session sign-ups", "applications" ].freeze
  WINDOWS_PER_PAGE = 8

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

    bars = report_bars(start_date, end_date, y_axis)
    pdf = build_pdf(title, y_axis, start_date, end_date, bars)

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

  def report_bars(start_date, end_date, y_axis)
    window_starts = [ start_date ]
    next_start = start_date + 1.year

    while next_start < end_date
      window_starts << next_start
      next_start = start_date + window_starts.length.years
    end

    window_starts.each_with_index.map do |range_start, i|
      range_end = if i == window_starts.length - 1
        end_date
      else
        window_starts[i + 1] - 1.day
      end

      time_range = range_start.in_time_zone...range_end.next_day.in_time_zone

      count = if y_axis == "applications"
        Volunteer.where(application_submitted_at: time_range).count
      else
        SessionRegistration.joins(:information_session)
          .where(information_sessions: { scheduled_at: time_range }).count
      end

      full_calendar_year = range_start.month == 1 && range_start.day == 1 &&
        range_end.month == 12 && range_end.day == 31 &&
        range_start.year == range_end.year

      label = if full_calendar_year
        range_start.year.to_s
      elsif range_start.year == range_end.year
        "#{range_start.strftime('%b %-d')} - #{range_end.strftime('%b %-d, %Y')}"
      else
        "#{range_start.strftime('%b %-d, %Y')} - #{range_end.strftime('%b %-d, %Y')}"
      end

      short_label = if range_start.year == range_end.year
        range_start.year.to_s
      else
        "#{range_start.year}-#{range_end.year}"
      end

      [ label, short_label, count ]
    end
  end

  def build_pdf(title, y_axis, start_date, end_date, bars)
    pdf = Prawn::Document.new
    max_count = bars.map(&:last).max.to_f.nonzero? || 1.0

    bars.each_slice(WINDOWS_PER_PAGE).with_index do |page_bars, page_index|
      pdf.start_new_page if page_index.positive?

      pdf.image Rails.root.join("app", "assets", "images", "child_focus_logo.jpg").to_s,
        width: 100, position: :center

      pdf.move_down 15
      pdf.text title, size: 18, style: :bold
      pdf.text "Report on: #{y_axis.capitalize}", size: 11
      pdf.text "Date range: #{start_date.iso8601} to #{end_date.iso8601}", size: 10

      if y_axis == "information session sign-ups"
        pdf.text "Registrations grouped by scheduled session date", size: 9
      end

      pdf.move_down 35

      chart_width = 400
      chart_height = 200
      slot_width = chart_width.to_f / page_bars.length
      bar_width = slot_width - [ slot_width * 0.2, 10 ].min
      base_y = pdf.cursor - chart_height

      pdf.stroke_color "999999"
      pdf.stroke_line [ 45, base_y ], [ 455, base_y ]

      page_bars.each_with_index do |(_label, short_label, count), i|
        bar_height = (count / max_count) * chart_height
        x = 50 + i * slot_width
        y = base_y + bar_height

        pdf.fill_color "4A90D9"
        pdf.fill_rectangle [ x, y ], bar_width, bar_height if count.positive?

        pdf.fill_color "000000"
        pdf.text_box short_label,
          at: [ x, base_y - 8 ],
          width: slot_width,
          size: 8,
          overflow: :shrink_to_fit,
          single_line: true

        pdf.draw_text count.to_s, at: [ x, y + 4 ], size: 9
      end

      pdf.move_cursor_to base_y - 35
      pdf.text "Report breakdown", size: 12, style: :bold
      pdf.move_down 5

      page_bars.each do |label, _short_label, count|
        pdf.text "#{label}: #{count}", size: 10
      end

      pdf.move_down 10
      pdf.text "Total: #{bars.sum(&:last)}", size: 12, style: :bold
    end

    pdf.number_pages "Page <page> of <total>",
      at: [ 0, 0 ], width: pdf.bounds.width, align: :right, size: 9

    pdf
  end
end
