class SystemManagementController < ApplicationController
  restrict_to_feature :system_management

  TABS = %w[frequencies tags employees referral_sources note_categories duplicates].freeze

  def show
    @tab = TABS.include?(params[:tab]) ? params[:tab] : "frequencies"
    @possible_duplicates = PossibleDuplicates.pairs if @tab == "duplicates"
    @possible_duplicate_count = @possible_duplicates&.size || PossibleDuplicates.count
    @users = User.where.not(id: current_user.id).order(:last_name, :first_name)
    @reminder_frequencies = ReminderFrequency.order(:title)
    @volunteer_tags = VolunteerTag.order(:title)
    @referral_sources = ReferralSource.order(:name)
    @note_categories = NoteCategory.ordered
  end

  def import
    file = params[:file]
    if file.present?
      VolunteerImportService.call(file.path)
      redirect_to system_management_path, notice: "Import complete."
    else
      redirect_to system_management_path, alert: "No file selected."
    end
  end

  def export_data
    title = params["Title"].presence || "export"
    export_format = params["export format"]
    status_filter = params["Status"]
    start_date = parse_iso_date(params["Start Date"])
    end_date = parse_iso_date(params["End Date"])

    if start_date && end_date && start_date > end_date
      return redirect_to system_management_path, alert: "Start Date cannot be after End Date"
    end

    volunteers = Volunteer.all

    if status_filter == "Attended an Information Session"
      volunteers = volunteers.where.not(first_session_attended_at: nil)
    elsif VolunteerStatus.exists?(key: status_filter)
      volunteers = volunteers.where(current_funnel_stage: status_filter)
    elsif status_filter.present?
      return redirect_to system_management_path, alert: "Choose a status from the list"
    end

  if start_date && end_date
    if status_filter == "Attended an Information Session"
      volunteers = volunteers.where(first_session_attended_at: start_date..end_date)
    elsif status_filter == "applied"
      volunteers = volunteers.where(application_submitted_at: start_date..end_date)
    elsif status_filter == "application_sent"
      volunteers = volunteers.where(application_sent_at: start_date..end_date)
    elsif status_filter == "deactivated"
      volunteers = volunteers.where(became_inactive_at: start_date..end_date)
    elsif status_filter.blank? || status_filter == "inquiry"
      volunteers = volunteers.where(inquiry_date: start_date..end_date)
    else
      volunteers = volunteers.where(stage_started_at: start_date..end_date)
    end
  end

    if export_format == "Excel"
      package = Axlsx::Package.new
      package.workbook.add_worksheet(name: "Data") do |sheet|
        sheet.add_row [ "Name", "Email", "Status" ]
        status_names = VolunteerStatus.names
        volunteers.each do |v|
          sheet.add_row [ v.full_name, v.email, status_names.fetch(v.current_funnel_stage) ]
        end
      end

      if Rails.env.test?
        File.binwrite(Rails.root.join("tmp", "test_downloads", "#{title}.xlsx"), package.to_stream.read)
        head :ok


      else
        send_data package.to_stream.read,
          filename: "#{title}.xlsx",
          type: "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
          disposition: "attachment"
      end
    end
  end
end
