class Volunteer < ApplicationRecord
  enum :preferred_contact_method, { email: 0, sms: 1, both: 2 }
  enum :inactive_reason, { time_expired: 0, no_response: 1, cancelled: 2, duplicate: 3, other: 4 }, prefix: true

  # Statuses the funnel rules below depend on, each with a check. The full list of
  # statuses is the volunteer_statuses table. Attending a session and bulk-sending applications only
  # act on these, so staff move volunteers on from an added status themselves.
  BUILT_IN_STAGES = %w[inquiry registered_for_info_session application_eligible application_sent applied deactivated].freeze
  BUILT_IN_STAGES.each do |stage|
    define_method(:"#{stage}?") { current_funnel_stage == stage }
  end

  belongs_to :volunteer_status, foreign_key: :current_funnel_stage, primary_key: :key
  belongs_to :referral_source, optional: true
  belongs_to :referred_by_volunteer, class_name: "Volunteer", optional: true
  belongs_to :vicinage, optional: true

  has_many :session_registrations, dependent: :destroy
  has_many :information_sessions, through: :session_registrations
  has_many :communications, dependent: :destroy
  has_many :notes, dependent: :destroy
  has_many :status_changes, dependent: :destroy
  has_many :scheduled_reminders, dependent: :destroy
  has_many :inquiry_form_submissions, dependent: :nullify
  has_many :inquiry_dismissals, dependent: :delete_all

  validates :first_name, presence: true
  validates :last_name, presence: true
  validates :email, presence: true, uniqueness: true

  delegate :name, to: :vicinage, prefix: true, allow_nil: true
  delegate :name, to: :referral_source, prefix: true, allow_nil: true

  scope :active, -> { where.not(current_funnel_stage: :deactivated) }
  scope :deactivated, -> { where(current_funnel_stage: :deactivated) }
  scope :never_attended, -> { where(first_session_attended_at: nil) }
  scope :awaiting_application_submission, lambda {
    where(current_funnel_stage: :application_sent).order(application_sent_at: :asc)
  }
  # Case-insensitive search; every word typed must match the first name, last name, email or phone,
  # so "harry kane" and "kane" both find Harry Kane. Phone matching ignores dashes and spaces,
  # so "7325550101" finds "732-555-0101".
  scope :search_matching, lambda { |query|
    query.to_s.split.reduce(all) do |relation, term|
      conditions = [ "volunteers.first_name ILIKE :term", "volunteers.last_name ILIKE :term", "volunteers.email ILIKE :term" ]
      phone_term = term.delete("-")
      conditions << "TRANSLATE(volunteers.phone, '- ', '') ILIKE :phone_term" if phone_term.present?
      relation.where(conditions.join(" OR "),
                     term: "%#{sanitize_sql_like(term)}%",
                     phone_term: "%#{sanitize_sql_like(phone_term)}%")
    end
  }

  # Volunteers who no-showed, cancelled or rescheduled this many times are flagged on the list
  REPEAT_MISS_THRESHOLD = 2

  # Counted from session registrations, which session outcome notes keep up to date
  scope :repeat_no_shows, lambda {
    where(id: SessionRegistration.missed.group(:volunteer_id)
                                 .having("COUNT(*) >= ?", REPEAT_MISS_THRESHOLD)
                                 .select(:volunteer_id))
  }

  # Most recent sign-up first, going by the session shown on each row, with anyone who has no session booked at the end
  scope :by_latest_sign_up, lambda {
    shown = SessionRegistration.shown_first.where("session_registrations.volunteer_id = volunteers.id")
                               .limit(1).select(Arel.sql(SessionRegistration::SIGNED_UP_AT_SQL))
    reorder(Arel.sql("(#{shown.to_sql}) DESC NULLS LAST"), :first_name, :last_name)
  }

  # When a volunteer last inquired: when they were added, or when they came back after being
  # inactive (by inquiring again or signing up for a session), whichever is later
  LAST_INQUIRED_AT_SQL = "GREATEST(volunteers.created_at, volunteers.reactivated_at)".freeze

  before_create :default_inquiry_date, :default_stage_started_at
  before_update :restart_stage_clock, if: :will_save_change_to_current_funnel_stage?
  after_save :cancel_pending_reminders_if_applied

  def attended_session?
    first_session_attended_at.present?
  end

  def days_in_current_stage
    return nil if stage_started_at.blank?

    ((Time.current - stage_started_at) / 1.day).floor
  end

  def status
    return :attended_session if attended_session?

    current_funnel_stage.to_sym
  end

  def can_reactivate?
    deactivated? && !inactive_reason_duplicate?
  end

  # A deactivated volunteer who inquires or registers again returns to the stage their history matches.
  def reactivate!(user: nil)
    return unless can_reactivate?

    assign_attributes(reactivated_at: Time.current, reactivation_count: reactivation_count + 1)
    change_status!(reactivation_stage, user: user, trigger: :event)
  end

  def mark_registered_for_info_session!
    return unless inquiry? && registered_for_upcoming_session?

    change_status!(:registered_for_info_session, trigger: :event)
  end

  def last_inquired_at
    [ created_at, reactivated_at ].compact.max
  end

  def came_back?
    reactivated_at.present? && reactivated_at > created_at
  end

  def full_name
    "#{first_name} #{last_name}"
  end

  # Staff-authored or system-captured notes (profile form, bulk list, communication callbacks).
  def add_staff_note(content:, user:, note_type: :general, note_category: nil)
    notes.create(content: content.to_s, user: user, note_type: note_type, note_category: note_category)
  end

  def add_staff_note!(content:, user:, note_type: :general, note_category: nil)
    notes.create!(content: content.to_s, user: user, note_type: note_type, note_category: note_category)
  end

  class OutcomeNoteError < StandardError; end

  def add_note_with_outcome!(content:, user:, note_category:, information_session: nil, new_information_session: nil)
    ActiveRecord::Base.transaction do
      note = add_staff_note!(content: content, user: user, note_category: note_category)
      registration = registration_for_outcome!(information_session, note_category) if note_category.session_outcome?

      case note_category.key
      when "attended_info_session"
        record_attendance!(registration, user: user)
      when "no_show", "cancelled"
        registration.update!(status: note_category.key)
        return_to_inquiry_if_dropped_off!(user: user)
      when "rescheduled"
        reschedule_registration!(registration, new_information_session, user: user)
      end
      change_status!(note_category.volunteer_status_key, user: user) if note_category.sets_status?

      note
    end
  end

  def change_status!(new_stage, user: nil, trigger: :manual)
    old_stage = current_funnel_stage
    new_stage_key = new_stage.to_s
    return if old_stage == new_stage_key

    update!(current_funnel_stage: new_stage_key)
    status_changes.create!(
      from_funnel_stage: old_stage.humanize,
      to_funnel_stage: new_stage_key.humanize,
      trigger: trigger,
      user: user
    )
  end

  def finalize_check_in_for_session!(information_session, user:)
    registration = SessionRegistration.find_or_initialize_by(
      volunteer: self,
      information_session: information_session
    )
    registration.status = :attended
    registration.checked_in_at = Time.current
    registration.save!

    update!(first_session_attended_at: Time.current) unless first_session_attended_at.present?
    reactivate!(user: user)
    change_status!(:application_eligible, user: user, trigger: :event) if inquiry? || registered_for_info_session?
  end

  # Staff action or automation: move to application_sent and record send time (idempotent on duplicate send).
  def record_application_sent!(user:, sent_at: Time.current)
    return false if application_sent_at.present?

    ActiveRecord::Base.transaction do
      change_status!(:application_sent, user: user) unless applied? || deactivated?
      update!(application_sent_at: sent_at)
    end
    true
  end

  def mark_application_submitted!(user:)
    ActiveRecord::Base.transaction do
      update!(application_submitted_at: Time.current)
      change_status!(:applied, user: user)
    end
  end

  # Registered volunteers stay registered while they still have an upcoming session.
  # Anyone who attended or has an application keeps their progress,
  # and deactivated volunteers stay deactivated.
  def return_to_inquiry_if_dropped_off!(user:)
    return unless (registered_for_info_session? || application_eligible?) && !attended_session?
    return if registered_for_upcoming_session?

    change_status!(:inquiry, user: user, trigger: :event)
  end

  private

  def reactivation_stage
    return :applied if application_submitted_at.present?
    return :application_sent if application_sent_at.present?
    return :application_eligible if attended_session?
    return :registered_for_info_session if registered_for_upcoming_session?

    :inquiry
  end

  def registered_for_upcoming_session?
    information_sessions.active.upcoming.merge(SessionRegistration.registered).exists?
  end

  def registration_for_outcome!(information_session, note_category)
    raise OutcomeNoteError, "Choose the session this note is about" if information_session.nil?

    registration = session_registrations.find_by(information_session: information_session) ||
      raise(OutcomeNoteError, "#{full_name} isn't registered for that session")
    if registration.attended? && note_category.key != "attended_info_session"
      raise OutcomeNoteError, "#{full_name} already attended that session, so it can't be marked #{note_category.name}"
    end

    registration
  end

  def record_attendance!(registration, user:)
    attended_at = registration.information_session.scheduled_at
    registration.update!(status: :attended, checked_in_at: registration.checked_in_at || attended_at)
    update!(first_session_attended_at: attended_at) if first_session_attended_at.blank?
    change_status!(:application_eligible, user: user, trigger: :event) if inquiry? || registered_for_info_session?
  end

  def reschedule_registration!(registration, new_information_session, user:)
    raise OutcomeNoteError, "Choose the session they're rescheduling to" if new_information_session.nil?
    if new_information_session == registration.information_session
      raise OutcomeNoteError, "Choose a different session to reschedule to"
    end

    raise OutcomeNoteError, "The session they're rescheduling to isn't active" unless new_information_session.active?

    new_registration = session_registrations.find_or_initialize_by(information_session: new_information_session)
    holds_spot = new_registration.persisted? && (new_registration.registered? || new_registration.attended?)
    if !holds_spot && new_information_session.spots_remaining&.<=(0)
      raise OutcomeNoteError, "The session they're rescheduling to is full"
    end

    registration.update!(status: :rescheduled)
    return if new_registration.attended?

    # Already registered for that session keeps the original sign-up time
    new_registration.registered_at = Time.current unless new_registration.persisted? && new_registration.registered?
    new_registration.update!(status: :registered)
    reactivate!(user: user)
  end

  def default_inquiry_date
    self.inquiry_date ||= created_at || Time.current
  end

  def default_stage_started_at
    self.stage_started_at ||= [ stage_date_on_record, reactivated_at ].compact.max || Time.current
  end

  def stage_date_on_record
    case current_funnel_stage.to_sym
    when :inquiry then inquiry_date
    when :application_eligible then first_session_attended_at
    when :application_sent then application_sent_at
    when :applied then application_submitted_at
    when :deactivated then became_inactive_at
    end
  end

  def restart_stage_clock
    self.stage_started_at = Time.current unless will_save_change_to_stage_started_at?
  end

  def cancel_pending_reminders_if_applied
    return unless saved_change_to_current_funnel_stage? && applied?

    scheduled_reminders.pending_reminders.update_all(status: ScheduledReminder.statuses[:cancelled])
  end
end
