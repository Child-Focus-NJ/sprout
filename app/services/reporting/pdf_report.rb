# frozen_string_literal: true

module Reporting
  class PdfReport
    BLUE = "164F78"
    TEAL = "176A9A"
    GRAY = "64748B"
    LIGHT = "E2E8F0"
    ROWS_PER_PAGE = 20

    def initialize(title:, report_type:, start_date:, end_date:)
      @title = title
      @report_type = report_type
      @start_date = start_date
      @end_date = end_date
      @rows = report_rows
      @period = report_period
      @bars = report_bars
    end

    def render
      @pdf = Prawn::Document.new(page_size: "LETTER", margin: 36)

      configure_font
      summary_page
      detail_pages
      activity_appendix if @bars.length > 14

      @pdf.fill_color GRAY

      @pdf.number_pages "Confidential - Internal Use Only",
        at: [ 0, 0 ], width: 360, size: 8

      @pdf.number_pages "Page <page> of <total>",
        at: [ 0, 0 ], width: @pdf.bounds.width,
        align: :right, size: 8

      @pdf.render
    end

    private

    def applications?
      @report_type == "applications"
    end

    def time_range
      @start_date.in_time_zone...@end_date.next_day.in_time_zone
    end

    def report_rows
      if applications?
        Volunteer.where(application_submitted_at: time_range)
          .order(:application_submitted_at, :last_name, :first_name, :id)
          .pluck(:id, :first_name, :last_name, :application_submitted_at)
          .map do |id, first, last, submitted|
            {
              volunteer_id: id,
              name: "#{first} #{last}",
              date: submitted.in_time_zone.to_date
            }
          end
      else
        SessionRegistration.joins(:volunteer, :information_session)
          .where(information_sessions: { scheduled_at: time_range })
          .order(
            "information_sessions.scheduled_at",
            "volunteers.last_name",
            "volunteers.first_name",
            "session_registrations.id"
          )
          .pluck(
            "volunteers.id",
            "volunteers.first_name",
            "volunteers.last_name",
            "information_sessions.scheduled_at",
            "information_sessions.name",
            "session_registrations.status"
          )
          .map do |id, first, last, scheduled, session, status|
            status = SessionRegistration.statuses.key(status) if status.is_a?(Integer)

            {
              volunteer_id: id,
              name: "#{first} #{last}",
              date: scheduled.in_time_zone.to_date,
              session: session,
              status: status
            }
          end
      end
    end

    def report_period
      days = (@end_date - @start_date).to_i + 1

      return :day if days <= 14
      return :week if days <= 62
      return :month if @end_date <= @start_date + 1.year

      :year
    end

    def report_windows
      starts = [ @start_date ]

      loop do
        next_start = case @period
        when :day
          starts.last + 1.day
        when :week
          starts.last + 1.week
        when :month
          starts.last.beginning_of_month + 1.month
        when :year
          @start_date + starts.length.years
        end

        break if next_start > @end_date
        break if @period == :year && next_start == @end_date

        starts << next_start
      end

      starts.each_with_index.map do |date, i|
        [ date, starts[i + 1] ? starts[i + 1] - 1.day : @end_date ]
      end
    end

    def range_label(first, last)
      if first == last
        first.strftime("%b %-d, %Y")
      elsif first == first.beginning_of_year && last == first.end_of_year
        first.year.to_s
      elsif first.year == last.year
        "#{first.strftime('%b %-d')} - #{last.strftime('%b %-d, %Y')}"
      else
        "#{first.strftime('%b %-d, %Y')} - #{last.strftime('%b %-d, %Y')}"
      end
    end

    def short_label(first, last)
      case @period
      when :day, :week
        first.strftime("%b %-d")
      when :month
        first.strftime("%b %y")
      when :year
        first.year == last.year ? first.year.to_s : "#{first.year}-#{last.year}"
      end
    end

    def report_bars
      windows = report_windows
      counts = Array.new(windows.length, 0)

      @rows.each do |row|
        index = windows.bsearch_index { |_first, last| last >= row[:date] }
        counts[index] += 1 if index
      end

      windows.each_with_index.map do |(first, last), i|
        {
          label: range_label(first, last),
          short: short_label(first, last),
          first: first,
          last: last,
          count: counts[i]
        }
      end
    end

    def configure_font
      normal = "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf"
      bold = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"

      return unless File.exist?(normal) && File.exist?(bold)

      @pdf.font_families.update(
        "ReportSans" => { normal: normal, bold: bold }
      )

      @pdf.font "ReportSans"
      @unicode_font = true
    end

    def display(value)
      text = value.to_s

      return text if @unicode_font

      text.encode(
        "Windows-1252",
        invalid: :replace, undef: :replace, replace: "?"
      ).encode("UTF-8")
    end

    def heading(text, size: 14)
      @pdf.fill_color BLUE
      @pdf.text display(text), size: size, style: :bold, kerning: false
      @pdf.fill_color "000000"
    end

    def section_rule
      @pdf.stroke_color LIGHT
      @pdf.stroke_horizontal_rule
      @pdf.move_down 10
    end

    def summary_page
      @pdf.image Rails.root.join(
        "app", "assets", "images", "child_focus_logo.jpg"
      ).to_s, width: 75, position: :right

      @pdf.fill_color GRAY
      @pdf.text "CHILD FOCUS | VOLUNTEER RECRUITMENT", size: 9

      @pdf.move_down 6

      @pdf.fill_color BLUE
      @pdf.text_box display(@title),
        at: [ 0, @pdf.cursor ],
        width: @pdf.bounds.width,
        height: 46,
        size: 22,
        style: :bold,
        overflow: :shrink_to_fit

      @pdf.move_down 48

      @pdf.fill_color "000000"
      @pdf.text "Report on: #{@report_type.capitalize}", size: 11
      @pdf.text "Date range: #{@start_date.iso8601} to #{@end_date.iso8601}", size: 10

      @pdf.move_down 10
      section_rule

      summary_metrics

      @pdf.move_down 10

      activity_title = {
        day: "Daily activity",
        week: "Weekly activity",
        month: "Monthly activity",
        year: "Yearly activity"
      }.fetch(@period)

      heading activity_title
      @pdf.move_down 18

      draw_chart

      if @bars.length <= 14
        heading "Activity breakdown", size: 12
        @pdf.move_down 5

        @bars.each do |bar|
          @pdf.text "#{bar[:label]}: #{bar[:count]}", size: 9
        end
      else
        @pdf.text "Long date ranges are grouped in the overview chart.", size: 9
        @pdf.text "See the activity appendix for individual periods.", size: 9
      end

      @pdf.move_down 8
      @pdf.text "Individual records begin on page 2.", size: 9
    end

    def summary_metrics
      total = @rows.length

      heading "Total: #{total}", size: 25
      @pdf.text applications? ? "Applications submitted" : "Session registrations",
        size: 11

      @pdf.move_down 6

      unless applications?
        unique = @rows.map { |row| row[:volunteer_id] }.uniq.length

        sessions = InformationSession.where(scheduled_at: time_range).count

        @pdf.text "Unique volunteers: #{unique}  |  Sessions scheduled: #{sessions}",
          size: 11, style: :bold

        @pdf.move_down 5

        outcomes = @rows.group_by { |row| row[:status] }

        labels = {
          "attended" => "Attended",
          "registered" => "Registered",
          "no_show" => "No-show",
          "cancelled" => "Cancelled",
          "rescheduled" => "Rescheduled"
        }

        heading "Registration outcomes", size: 11

        @pdf.text labels.map { |status, label|
          "#{label}: #{outcomes.fetch(status, []).length}"
        }.join("  |  "), size: 10

        @pdf.move_down 4

        @pdf.text "Grouped by scheduled session date. Outcomes reflect current status.",
          size: 9
      end

      @pdf.move_down 6

      if total.zero?
        @pdf.text "No matching records were found.", size: 10
      else
        highest = @bars.map { |bar| bar[:count] }.max
        peaks = @bars.select { |bar| bar[:count] == highest }

        peak_label = peaks.one? ? peaks.first[:label] : "#{peaks.length} periods tied"

        @pdf.text "Peak activity: #{peak_label} (#{highest})", size: 10

        active = @bars.count { |bar| bar[:count].positive? }

        @pdf.text "Periods with activity: #{active} of #{@bars.length}", size: 10
      end
    end

    def chart_bars
      return @bars if @bars.length <= 14

      group_size = (@bars.length / 14.0).ceil

      @bars.each_slice(group_size).map do |group|
        {
          short: "#{group.first[:first].year}-#{group.last[:last].year}",
          count: group.sum { |bar| bar[:count] }
        }
      end
    end

    def draw_chart
      bars = chart_bars
      highest = bars.map { |bar| bar[:count] }.max

      tick_step = [ (highest / 4.0).ceil, 1 ].max
      chart_max = tick_step * 4.0

      x_start = 30
      width = @pdf.bounds.width - 40
      height = 100
      base = @pdf.cursor - height

      slot = width.to_f / bars.length
      bar_width = [ slot * 0.6, 28 ].min

      5.times do |i|
        value = i * tick_step
        y = base + height * value / chart_max

        @pdf.stroke_color LIGHT
        @pdf.stroke_line [ x_start, y ], [ x_start + width, y ]

        @pdf.fill_color GRAY
        @pdf.draw_text value.to_s, at: [ 0, y - 3 ], size: 8
      end

      bars.each_with_index do |bar, i|
        count = bar[:count]
        center = x_start + slot * (i + 0.5)
        bar_height = count * height / chart_max

        @pdf.fill_color TEAL

        if count.positive?
          @pdf.fill_rectangle(
            [ center - bar_width / 2, base + bar_height ],
            bar_width,
            bar_height
          )
        end

        @pdf.fill_color "000000"

        text_width = @pdf.width_of(count.to_s, size: 8)

        @pdf.draw_text count.to_s,
          at: [ center - text_width / 2, base + bar_height + 4 ],
          size: 8

        @pdf.text_box bar[:short],
          at: [ x_start + i * slot, base - 6 ],
          width: slot,
          height: 18,
          align: :center,
          size: 8,
          overflow: :shrink_to_fit
      end

      @pdf.move_cursor_to base - 30
    end

    def detail_pages
      headers = if applications?
        [ "#", "Volunteer name", "Application submitted" ]
      else
        [ "#", "Volunteer name", "Session date", "Information session", "Outcome" ]
      end

      widths = applications? ? [ 35, 300, 205 ] : [ 28, 145, 90, 185, 92 ]

      pages = @rows.each_slice(ROWS_PER_PAGE).to_a
      pages = [ [] ] if pages.empty?

      pages.each_with_index do |rows, page_index|
        @pdf.start_new_page

        heading applications? ? "Application roster" : "Volunteer registration roster",
          size: 19

        @pdf.text "#{@start_date.iso8601} to #{@end_date.iso8601}", size: 10
        @pdf.move_down 6

        offset = page_index * ROWS_PER_PAGE

        unless rows.empty?
          @pdf.text "Records #{offset + 1}-#{offset + rows.length} of #{@rows.length}",
            size: 10
        end

        @pdf.move_down 12
        table_row(headers, widths, header: true)

        rows.each_with_index do |row, i|
          cells = [
            (offset + i + 1).to_s,
            row[:name],
            row[:date].strftime("%b %-d, %Y")
          ]

          unless applications?
            status = row[:status] == "no_show" ? "No-show" : row[:status].to_s.humanize

            cells += [ row[:session], status ]
          end

          table_row(cells, widths, alternate: i.even?)
        end

        if rows.empty?
          @pdf.move_down 10
          @pdf.text "No matching records for this date range.", size: 11
        end
      end
    end

    def table_row(cells, widths, header: false, alternate: false)
      height = 28
      y = @pdf.cursor

      @pdf.fill_color header ? BLUE : (alternate ? "F1F5F9" : "FFFFFF")

      @pdf.fill_rectangle [ 0, y ], widths.sum, height

      x = 0

      cells.each_with_index do |cell, i|
        @pdf.fill_color header ? "FFFFFF" : "000000"

        @pdf.text_box display(cell),
          at: [ x + 4, y - 3 ],
          width: widths[i] - 8,
          height: height - 6,
          size: 9,
          style: header ? :bold : :normal,
          valign: :center,
          overflow: :shrink_to_fit,
          min_font_size: 6

        x += widths[i]
      end

      @pdf.fill_color "000000"
      @pdf.move_down height
    end

    def activity_appendix
      @bars.each_slice(20) do |bars|
        @pdf.start_new_page

        heading "Detailed activity breakdown", size: 19
        @pdf.move_down 15

        table_row(
          [ "Period", "Count", "Share of total" ],
          [ 330, 90, 120 ],
          header: true
        )

        bars.each_with_index do |bar, i|
          share = @rows.empty? ? 0 : (bar[:count] * 100.0 / @rows.length).round(1)

          table_row(
            [ bar[:label], bar[:count], "#{share}%" ],
            [ 330, 90, 120 ],
            alternate: i.even?
          )
        end
      end
    end
  end
end
