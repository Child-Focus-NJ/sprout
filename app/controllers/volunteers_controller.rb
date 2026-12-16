class VolunteersController < ApplicationController
  before_action :set_volunteer, only: [ :show, :update, :destroy, :update_status, :send_application, :mark_submitted, :sms, :sms_template, :send_sms, :update_note, :destroy_note, :email, :email_template, :send_email ]

  def index
    @filters = list_filter_params
    session[:volunteer_list_filters] = @filters
    @vicinages = Vicinage.numerical
    @inquiry_sources = ReferralSource.active.menu_order

    matching = Volunteer.includes(:vicinage, :information_sessions).order(:first_name, :last_name)
    matching = matching.search_matching(@filters[:q]) if @filters[:q]
    matching = matching.where(vicinage_id: @filters[:vicinage_id]) if @filters[:vicinage_id]
    matching = matching.where(referral_source_id: @filters[:referral_source_id]) if @filters[:referral_source_id]
    matching = matching.where(stage_started_at: @filters[:status_from].beginning_of_day..) if @filters[:status_from]
    matching = matching.where(stage_started_at: ..@filters[:status_to].end_of_day) if @filters[:status_to]
    matching = matching.repeat_no_shows if @filters[:repeat_no_shows]
    # Tab counts follow the search, so each tab shows how many matches are at that status
    @status_counts = matching.reorder(nil).group(:current_funnel_stage).count
    @volunteers = @filters[:status] ? matching.where(current_funnel_stage: @filters[:status]) : matching
    @volunteers = @volunteers.reorder(inquiry_date: :desc, first_name: :asc, last_name: :asc) if @filters[:status] == "inquiry"
    if @filters[:status] == "registered_for_info_session"
      @volunteers = @volunteers.by_latest_sign_up
      @latest_registrations = SessionRegistration.latest_by_volunteer(@volunteers.reorder(nil).select(:id))
    end
    # Missed sessions per listed volunteer and outcome, e.g. { [id, "no_show"] => 2 }, for the row flags
    @missed_session_counts = SessionRegistration.missed.where(volunteer_id: @volunteers.reorder(nil).select(:id))
                                                .group(:volunteer_id, :status).count
  end

  def show
    filter = params[:filter].to_s
    @timeline_filter = filter.presence || "all"
    @timeline_entries = VolunteerTimeline.entries_for(@volunteer, filter: @timeline_filter)
  end

  def update
    if @volunteer.update(volunteer_params)
      redirect_to volunteer_path(@volunteer), notice: "Volunteer profile updated"
    else
      filter = params[:filter].to_s
      @timeline_filter = filter.presence || "all"
      @timeline_entries = VolunteerTimeline.entries_for(@volunteer, filter: @timeline_filter)
      flash.now[:alert] = @volunteer.errors.full_messages.to_sentence
      render :show, status: :unprocessable_entity
    end
  end

  def destroy
    name = @volunteer.full_name
    @volunteer.destroy
    redirect_to volunteers_path, notice: "#{name} was deleted."
  end

  def sms
  end

  def sms_template
    template = Sms::MailchimpOutbound.template!(params[:template_id])
    render json: { body: template.render_body(@volunteer) }
  rescue Sms::MailchimpOutbound::InvalidTemplateError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def send_sms
    communication = Sms::MailchimpOutbound.deliver!(
      volunteer: @volunteer,
      body: params[:message],
      sent_by_user: current_user,
      consent: params[:consent],
      template_id: params[:template_id]
    )
    notice = communication.queued? ? "SMS queued by Mailchimp" : "SMS sent to Mailchimp"
    redirect_to return_path_for(@volunteer), notice: notice
  rescue Sms::MailchimpOutbound::Error => e
    @message = params[:message].to_s
    @consent = params[:consent].to_s
    @template_id = params[:template_id].to_s
    flash.now[:alert] = e.message
    render :sms, status: :unprocessable_entity
  end

  def add_note
    volunteer = Volunteer.find(params[:id])
    note_category = selected_note_category
    return add_note_with_outcome(volunteer, note_category) if note_category&.updates_records?

    note = volunteer.add_staff_note(
      content: params[:note].to_s,
      user: current_user,
      note_type: :general,
      note_category: note_category
    )
    if note.persisted?
      redirect_to return_path_for(volunteer), notice: "Note saved for #{volunteer.full_name}"
    else
      redirect_to return_path_for(volunteer), alert: note.errors.full_messages.to_sentence
    end
  end

  def update_note
    note = @volunteer.notes.find(params[:note_id])
    raise ActiveRecord::RecordNotFound unless note.editable_by?(current_user)

    note.content = params[:note].to_s
    new_category = selected_note_category
    if new_category && !note.note_category.updates_records? && !new_category.updates_records?
      note.note_category = new_category
    end
    note.edited_at = Time.current if note.changed?

    if note.save
      redirect_to volunteer_path(@volunteer, filter: params[:filter].presence), notice: "Note updated"
    else
      redirect_to volunteer_path(@volunteer, filter: params[:filter].presence, edit_note_id: note.id),
                  alert: note.errors.full_messages.to_sentence
    end
  end

  def destroy_note
    note = @volunteer.notes.find(params[:note_id])
    raise ActiveRecord::RecordNotFound unless note.deletable_by?(current_user)

    if note.destroy
      redirect_to volunteer_path(@volunteer, filter: params[:filter].presence),
                  notice: "Note deleted", status: :see_other
    else
      redirect_to volunteer_path(@volunteer, filter: params[:filter].presence),
                  alert: note.errors.full_messages.to_sentence, status: :see_other
    end
  end

  # "Open full email page" in the popup brings its draft along
  def email
    @subject = params[:subject].to_s
    @message = params[:message].to_s
    @template_id = params[:template_id].to_s
  end

  # The chosen template's subject and message with this volunteer's details filled in, for staff to edit
  def email_template
    template = Email::MailchimpOutbound.template!(params[:template_id])
    render json: template.render_for(@volunteer)
  rescue Email::MailchimpOutbound::InvalidTemplateError => e
    render json: { error: e.message }, status: :unprocessable_entity
  end

  def send_email
    communication = Email::MailchimpOutbound.deliver!(
      volunteer: @volunteer, subject: params[:subject], body: params[:message], sent_by_user: current_user,
      template_id: params[:template_id].presence
    )
    notice = communication.queued? ? "Email queued by Mailchimp" : "Email sent to Mailchimp"
    redirect_to return_path_for(@volunteer), notice: notice
  rescue Email::MailchimpOutbound::Error => e
    @subject = params[:subject].to_s
    @message = params[:message].to_s
    @template_id = params[:template_id].to_s
    flash.now[:alert] = e.message
    render :email, status: :unprocessable_entity
  end

  def bulk_add_note
    volunteers = selected_volunteers
    note_content = params[:note].to_s
    list_path = bulk_return_path

    return redirect_to(list_path, alert: "Select at least one volunteer") if volunteers.empty?

    if note_content.blank?
      redirect_to list_path, alert: "Content can't be blank"
      return
    end

    if note_content.length > Note::MAX_CONTENT_LENGTH
      redirect_to list_path, alert: "Content is too long (maximum is #{Note::MAX_CONTENT_LENGTH} characters)"
      return
    end

    note_category = selected_note_category
    if note_category&.updates_records?
      redirect_to list_path, alert: "#{note_category.name} notes update one volunteer's records, so add them one volunteer at a time"
      return
    end

    volunteers.each do |volunteer|
      volunteer.add_staff_note(content: note_content, user: current_user, note_type: :general, note_category: note_category)
    end

    redirect_to list_path, notice: "Note added to #{helpers.pluralize(volunteers.size, 'volunteer')}"
  end

  # Texts every selected volunteer who has a phone number; the rest are skipped and named (a few of
  # them, plus a count) so staff know who didn't get it.
  def bulk_send_sms
    volunteers = selected_volunteers
    list_path = bulk_return_path
    return redirect_to(list_path, alert: "Select at least one volunteer") if volunteers.empty?

    no_phone = volunteers.where("COALESCE(TRIM(volunteers.phone), '') = ''")
    sent = queued = uncertain = failed = 0
    volunteers.where("COALESCE(TRIM(volunteers.phone), '') <> ''").find_each do |volunteer|
      communication = Sms::MailchimpOutbound.deliver!(
        volunteer: volunteer, body: params[:message], sent_by_user: current_user, consent: params[:consent],
        template_id: params[:template_id], personalize: true
      )
      communication.queued? ? queued += 1 : sent += 1
    rescue Sms::MailchimpOutbound::MessageTooLongError => e
      return redirect_to(list_path, alert: e.message) if params[:template_id].blank?

      failed += 1
    rescue Sms::MailchimpOutbound::BlankMessageError,
           Sms::MailchimpOutbound::MissingConsentError, Sms::MailchimpOutbound::ConfigurationError,
           Sms::MailchimpOutbound::InvalidTemplateError => e
      # Same message for everyone, so stop at the first one
      return redirect_to(list_path, alert: e.message)
    rescue Sms::MailchimpOutbound::UncertainDeliveryError
      uncertain += 1
    rescue Sms::MailchimpOutbound::Error
      failed += 1
    end

    summary = [ sent.zero? ? "No SMS sent." : "SMS sent to #{helpers.pluralize(sent, 'volunteer')}." ]
    summary << "SMS queued by Mailchimp for #{helpers.pluralize(queued, 'volunteer')}." if queued.positive?
    summary << "#{uncertain} SMS could not be confirmed. Check Mailchimp activity before resending." if uncertain.positive?
    skipped = no_phone.count
    summary << "Skipped #{skipped} with no phone number: #{some_names(no_phone, skipped)}." if skipped.positive?
    summary << "#{failed} couldn't be sent." if failed.positive?
    redirect_to list_path, (sent.zero? && queued.zero? ? :alert : :notice) => summary.join(" ")
  end

  # Emails an active email template to each selected volunteer, filled in with their details. Each
  # one goes on the volunteer's timeline and is sent in the background.
  def bulk_send_email
    list_path = bulk_return_path
    return redirect_to(list_path, alert: Email::DISABLED_MESSAGE) unless Email.sending_enabled?

    volunteers = selected_volunteers
    return redirect_to(list_path, alert: "Select at least one volunteer") if volunteers.empty?

    template = CommunicationTemplate.active.email.find_by(id: params[:template_id].presence)
    return redirect_to(list_path, alert: "Choose an active email template") unless template

    result = Email::TemplateDelivery.deliver_all_later(volunteers, template: template, sent_by_user: current_user)
    redirect_to list_path, (result.queued.zero? ? :alert : :notice) => bulk_email_summary(template, result)
  end

  # Emails the application to selected volunteers who are still at inquiry, registered or eligible and haven't
  # had one yet. Anyone else is skipped. A volunteer is marked sent only after Mailchimp accepts.
  def bulk_send_application
    volunteers = selected_volunteers
    list_path = bulk_return_path
    return redirect_to(list_path, alert: "Select at least one volunteer") if volunteers.empty?

    ready, skipped = volunteers.partition do |volunteer|
      volunteer.application_sent_at.nil? &&
        (volunteer.inquiry? || volunteer.registered_for_info_session? || volunteer.application_eligible?)
    end

    sent = queued = uncertain = failed = 0
    ready.each do |volunteer|
      communication = Email::VolunteerNotifications.application!(volunteer: volunteer, sent_by_user: current_user)
      communication.queued? ? queued += 1 : sent += 1
    rescue Email::MailchimpOutbound::ConfigurationError => e
      return redirect_to(list_path, alert: e.message)
    rescue Email::MailchimpOutbound::Error
      latest = volunteer.communications.email.where(purpose: "application").order(:id).last
      latest&.pending? ? uncertain += 1 : failed += 1
    end

    summary = [ sent.zero? ? "No applications sent." : "Application sent to #{helpers.pluralize(sent, 'volunteer')}." ]
    summary << "Application email queued by Mailchimp for #{helpers.pluralize(queued, 'volunteer')}." if queued.positive?
    summary << "#{helpers.pluralize(uncertain, 'application email')} could not be confirmed. Check Mailchimp activity before resending." if uncertain.positive?
    summary << "Skipped #{skipped.size} who already had one or whose status doesn't get one." if skipped.any?
    summary << "#{failed} couldn't be sent." if failed.positive?
    redirect_to list_path, (sent.zero? && queued.zero? ? :alert : :notice) => summary.join(" ")
  end

  def update_status
    @volunteer.change_status!(params[:status], user: current_user)
    redirect_to volunteer_path(@volunteer)
  rescue ActiveRecord::RecordInvalid => e
    redirect_to volunteer_path(@volunteer), alert: e.record.errors.full_messages.to_sentence
  end

  def send_application
    communication = Email::VolunteerNotifications.application!(volunteer: @volunteer, sent_by_user: current_user)
    notice = communication.queued? ? "Application email queued by Mailchimp" : "Application email sent to Mailchimp"
    redirect_to volunteer_path(@volunteer), notice: notice
  rescue Email::MailchimpOutbound::Error => e
    redirect_to volunteer_path(@volunteer), alert: e.message
  end

  def mark_submitted
    @volunteer.mark_application_submitted!(user: current_user)
    redirect_to volunteer_path(@volunteer), notice: "Application recorded. Staff have been notified."
  end

  private

  def add_note_with_outcome(volunteer, note_category)
    volunteer.add_note_with_outcome!(
      content: params[:note].to_s,
      user: current_user,
      note_category: note_category,
      information_session: volunteer.information_sessions.find_by(id: params[:information_session_id].presence),
      new_information_session: InformationSession.upcoming.find_by(id: params[:new_information_session_id].presence)
    )
    redirect_to return_path_for(volunteer), notice: "Note saved for #{volunteer.full_name}"
  rescue Volunteer::OutcomeNoteError => e
    redirect_to return_path_for(volunteer), alert: e.message
  rescue ActiveRecord::RecordInvalid => e
    redirect_to return_path_for(volunteer), alert: e.record.errors.full_messages.to_sentence
  end

  def set_volunteer
    @volunteer = Volunteer.find(params[:id])
  end

  # The note/SMS popup sends the page it was opened from, so staff land back on the
  # profile or the same filtered list
  def return_path_for(volunteer)
    url_from(params[:return_to]) || volunteer_path(volunteer)
  end

  def selected_note_category
    NoteCategory.find_by(id: params[:note_category_id].presence)
  end

  def selected_volunteers
    Volunteer.where(id: Array(params[:volunteer_ids]).reject(&:blank?))
  end

  # The first few names plus a count of the rest, so the message stays short (and fits in the
  # session cookie the flash lives in) no matter how many volunteers are in the list
  def some_names(scope, total, shown: 3)
    names = scope.order(:first_name, :last_name).limit(shown).pluck(:first_name, :last_name).map { |name| name.join(" ") }
    rest = total - names.size
    (rest.positive? ? names + [ "#{helpers.number_with_delimiter(rest)} more" ] : names).to_sentence
  end

  def bulk_email_summary(template, result)
    summary = []
    if result.queued.zero?
      summary << "No emails sent."
    else
      # Names aren't length-limited and the flash lives in the session cookie, so truncate
      summary << "Sending \"#{template.name.truncate(80)}\" to #{helpers.pluralize(result.queued, 'volunteer')}. " \
                 "Each email is on their timeline."
    end
    if result.not_queued.positive?
      failed = helpers.pluralize(result.not_queued, "email")
      verb = result.not_queued == 1 ? "is" : "are"
      summary << "#{failed} couldn't be queued and #{verb} marked failed. Send again to those volunteers."
    end
    summary.join(" ")
  end

  # Bulk actions go back to the same filtered list they were sent from
  def bulk_return_path
    url_from(params[:return_to]) || volunteers_path(list_filter_params)
  end

  # Search/filter values for the volunteers list. Unknown statuses, vicinages, inquiry sources and
  # dates are dropped so a stale or hand-edited URL shows the full list instead of nothing.
  def list_filter_params
    vicinage_param = params[:vicinage_id].to_s.presence
    vicinage_id = vicinage_param && Vicinage.where(id: vicinage_param).pick(:id)
    source_param = params[:referral_source_id].to_s.presence
    referral_source_id = source_param && ReferralSource.active.where(id: source_param).pick(:id)

    {
      q: params[:q].to_s.strip.presence,
      status: params[:status].presence_in(VolunteerStatus.pluck(:key)),
      vicinage_id: vicinage_id,
      referral_source_id: referral_source_id,
      status_from: filter_date(params[:status_from]),
      status_to: filter_date(params[:status_to]),
      repeat_no_shows: ("1" if params[:repeat_no_shows] == "1")
    }.compact
  end

  def filter_date(value)
    Date.iso8601(value.to_s)
  rescue Date::Error
    nil
  end

  def volunteer_params
    params.require(:volunteer).permit(:first_name, :last_name, :email, :phone, :vicinage_id, :referral_source_id)
  end
end
