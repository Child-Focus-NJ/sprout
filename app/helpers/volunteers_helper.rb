module VolunteersHelper
  # Status names by key from the volunteer_statuses table, read once per page.
  def volunteer_status_names
    @volunteer_status_names ||= VolunteerStatus.names
  end

  # [label, value] pairs for the status tabs and dropdowns, worded the same as the badges.
  def volunteer_status_options
    volunteer_status_names.map { |stage, name| [ name, stage ] }
  end

  # Color modifier for a stage, e.g. "status-badge--application-sent".
  def volunteer_status_color_class(stage)
    "status-badge--#{stage.to_s.tr('_', '-')}"
  end

  # One tab on the Volunteers list. Status tabs use the same colors as that status's badge;
  # the "All" tab (no stage) is neutral. Tabs keep the current name search.
  def volunteer_status_tab(label, stage, count, active:, filters: {})
    classes = [ "volunteer-status-tab", stage ? "status-badge #{volunteer_status_color_class(stage)}" : "volunteer-status-tab--all" ]
    classes << "volunteer-status-tab--active" if active

    link_to volunteers_path(filters.except(:status).merge(status: stage).compact), class: classes, aria: { current: ("page" if active) } do
      safe_join([ label, tag.span(number_with_delimiter(count), class: "volunteer-status-tab__count") ], " ")
    end
  end

  MISSED_SESSION_LABELS = { "no_show" => "no-show", "cancelled" => "cancellation", "rescheduled" => "reschedule" }.freeze

  # Flag for a volunteer who keeps missing info sessions, e.g. "2 no-shows · 1 reschedule".
  # counts maps [volunteer_id, status] to how many registrations ended that way.
  def missed_sessions_flag(counts, volunteer)
    by_status = SessionRegistration::MISSED_STATUSES.index_with { |status| counts.fetch([ volunteer.id, status ], 0) }
    return if by_status.values.sum < Volunteer::REPEAT_MISS_THRESHOLD

    text = by_status.filter_map { |status, count| pluralize(count, MISSED_SESSION_LABELS.fetch(status)) if count.positive? }
    tag.span(text.join(" · "), class: "missed-sessions-flag", title: "Repeatedly missed info sessions")
  end

  def status_date_range_label(from, to)
    from_text, to_text = [ from, to ].map { |date| date&.strftime("%b %-d, %Y") }
    return "#{from_text} – #{to_text}" if from && to

    from ? "from #{from_text}" : "until #{to_text}"
  end

  # Heading for a profile timeline entry (e.g. :sms -> "SMS", :status_change -> "Status change").
  def timeline_entry_label(kind)
    kind == :sms ? "SMS" : kind.to_s.humanize
  end

  MESSAGE_DIALOG_LABELS = { note: "Add Note", sms: "Send SMS", email: "Send Email" }.freeze

  def sms_template_options
    CommunicationTemplate.active.sms.order(:name).map do |template|
      [ template.name, template.id, { data: { body: template.body } } ]
    end
  end

  def email_template_options
    CommunicationTemplate.active.email.order(:name).pluck(:name, :id)
  end

  # Icons from Heroicons (https://heroicons.com, by Tailwind Labs, MIT license), 24px outline set:
  # "pencil-square" for notes, "device-phone-mobile" for SMS and "envelope" for email. Same set as the list's search and filter icons.
  MESSAGE_ICON_PATHS = {
    note: "m16.862 4.487 1.687-1.688a1.875 1.875 0 1 1 2.652 2.652L10.582 16.07a4.5 4.5 0 0 1-1.897 1.13L6 18l.8-2.685a4.5 4.5 0 0 1 1.13-1.897l8.932-8.931Zm0 0L19.5 7.125M18 14v4.75A2.25 2.25 0 0 1 15.75 21H5.25A2.25 2.25 0 0 1 3 18.75V8.25A2.25 2.25 0 0 1 5.25 6H10",
    sms: "M10.5 1.5H8.25A2.25 2.25 0 0 0 6 3.75v16.5a2.25 2.25 0 0 0 2.25 2.25h7.5A2.25 2.25 0 0 0 18 20.25V3.75a2.25 2.25 0 0 0-2.25-2.25H13.5m-3 0V3h3V1.5m-3 0h3m-3 18.75h3",
    email: "M21.75 6.75v10.5a2.25 2.25 0 0 1-2.25 2.25h-15a2.25 2.25 0 0 1-2.25-2.25V6.75m19.5 0A2.25 2.25 0 0 0 19.5 4.5h-15a2.25 2.25 0 0 0-2.25 2.25m19.5 0v.243a2.25 2.25 0 0 1-1.07 1.916l-7.5 4.615a2.25 2.25 0 0 1-2.36 0L3.32 8.91a2.25 2.25 0 0 1-1.07-1.916V6.75"
  }.freeze

  def message_icon(tab)
    tag.svg(class: "message-icon", viewBox: "0 0 24 24", fill: "none", stroke: "currentColor",
            stroke_width: "1.5", aria: { hidden: true }) do
      tag.path(stroke_linecap: "round", stroke_linejoin: "round", d: MESSAGE_ICON_PATHS.fetch(tab))
    end
  end

  # An icon button that opens the note/SMS/email popup for this volunteer on the given tab.
  # The tooltip and screen reader label carry the words since the button only shows an icon.
  def message_dialog_button(volunteer, tab, css_class: "button-link")
    no_phone = volunteer.phone.blank?
    disabled = tab == :sms && no_phone
    label = MESSAGE_DIALOG_LABELS.fetch(tab)
    label = "#{label} (no phone number on file)" if disabled

    tag.button(
      message_icon(tab),
      type: "button",
      class: "#{css_class} icon-button",
      disabled: disabled,
      title: label,
      aria: { label: label },
      data: {
        message_dialog_open: tab,
        volunteer_name: volunteer.full_name,
        note_url: add_note_volunteer_path(volunteer),
        sms_url: send_sms_volunteer_path(volunteer),
        note_authenticity_token: form_authenticity_token(form_options: { action: add_note_volunteer_path(volunteer), method: "post" }),
        sms_authenticity_token: form_authenticity_token(form_options: { action: send_sms_volunteer_path(volunteer), method: "post" }),
        sms_template_url: sms_template_volunteer_path(volunteer),
        sms_compose_url: sms_volunteer_path(volunteer),
        email_url: send_email_volunteer_path(volunteer),
        email_authenticity_token: form_authenticity_token(form_options: { action: send_email_volunteer_path(volunteer), method: "post" }),
        email_template_url: email_template_volunteer_path(volunteer),
        email_compose_url: email_volunteer_path(volunteer),
        email: volunteer.email,
        phone: volunteer.phone,
        has_phone: !no_phone,
        note_sessions: note_session_options(volunteer)
      }
    )
  end

  # The volunteer's info sessions, newest first, for the popup's Session picker on session outcome notes
  def note_session_options(volunteer)
    volunteer.information_sessions.sort_by(&:scheduled_at).reverse.map { |session| [ session.label, session.id ] }
  end

  # Bulk toolbar button that opens the same note/SMS popup for every selected volunteer on the list
  def bulk_message_button(tab)
    tag.button(
      safe_join([ message_icon(tab), MESSAGE_DIALOG_LABELS.fetch(tab) ]),
      type: "button",
      class: "button-link bulk-toolbar__button",
      data: {
        message_dialog_open: tab,
        message_dialog_bulk: true,
        note_url: bulk_add_note_volunteers_path,
        sms_url: bulk_send_sms_volunteers_path,
        note_authenticity_token: form_authenticity_token(form_options: { action: bulk_add_note_volunteers_path, method: "post" }),
        sms_authenticity_token: form_authenticity_token(form_options: { action: bulk_send_sms_volunteers_path, method: "post" })
      }
    )
  end

  def volunteer_status_badge(volunteer)
    stage = volunteer.current_funnel_stage.to_s
    label = volunteer_status_names.fetch(stage)

    tag.span(
      label,
      class: "status-badge #{volunteer_status_color_class(stage)}",
      title: "Status: #{label}"
    )
  end
end
