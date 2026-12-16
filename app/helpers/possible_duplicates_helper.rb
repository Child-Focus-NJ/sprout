module PossibleDuplicatesHelper
  MergeChoice = Data.define(:key, :label, :options, :selected_id, :note)

  CONTACT_METHOD_LABELS = { "email" => "Email", "sms" => "SMS", "both" => "Email and SMS" }.freeze

  # Choices for the Merge popup. Email, phone and preferred contact default to the newer record.
  def merge_choices(pair)
    older, newer = pair.volunteer, pair.other_volunteer
    further_along = merge_stage_rank(newer) > merge_stage_rank(older) ? newer : older

    [
      merge_choice(VolunteerMerge::KEEP_PROFILE, "Keep profile", older, newer, default: older) do |volunteer|
        "#{volunteer.full_name} (#{volunteer.email}), added #{volunteer.created_at.strftime('%b %-d, %Y')}"
      end,
      merge_choice("name", "Name", older, newer, default: older, &:full_name),
      merge_choice("email", "Email", older, newer, default: newer, &:email),
      merge_choice("phone", "Phone", older, newer, default: newer) { |volunteer| volunteer.phone.presence },
      merge_choice("contact_method", "Preferred contact", older, newer, default: newer) do |volunteer|
        CONTACT_METHOD_LABELS.fetch(volunteer.preferred_contact_method)
      end,
      merge_choice("status", "Status", older, newer, default: further_along) { |volunteer| merge_status_label(volunteer) }
    ]
  end

  def merge_choice(key, label, *volunteers, default:)
    present = volunteers.filter_map { |volunteer| (text = yield(volunteer)) && [ volunteer.id, text ] }
    options = present.uniq(&:last)
    note = merge_choice_note(present, options)
    options = [ [ volunteers.first.id, "No #{label.downcase}" ] ] if options.empty?
    selected_id = options.map(&:first).include?(default.id) ? default.id : options.first.first

    MergeChoice.new(key:, label:, options:, selected_id:, note:)
  end

  # Why a field shows one value instead of a choice
  def merge_choice_note(present, options)
    return "Neither record has one" if present.empty?
    return "Only one record has one" if present.one?

    "Same on both" if options.one?
  end

  # Funnel order from the volunteer_statuses table, with deactivated lowest,
  # so the status choice starts on whichever record is further along
  def merge_stage_rank(volunteer)
    stage = volunteer.current_funnel_stage
    stage == "deactivated" ? -1 : volunteer_status_names.keys.index(stage).to_i
  end

  def merge_status_label(volunteer)
    stage = volunteer.current_funnel_stage
    label = volunteer_status_names.fetch(stage) { stage.humanize }
    return label unless volunteer.deactivated? && volunteer.inactive_reason.present?

    "#{label} (#{volunteer.inactive_reason.humanize(capitalize: false)})"
  end
end
