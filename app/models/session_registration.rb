class SessionRegistration < ApplicationRecord
  enum :status, { registered: 0, attended: 1, no_show: 2, cancelled: 3, rescheduled: 4 }

  belongs_to :volunteer
  belongs_to :information_session

  validates :volunteer_id, uniqueness: { scope: :information_session_id, message: "already registered for this session" }

  # Outcomes where the volunteer didn't make it to the session they signed up for
  MISSED_STATUSES = %w[no_show cancelled rescheduled].freeze

  # When they registered. Rows saved before registered_at was filled in fall back to created_at.
  SIGNED_UP_AT_SQL = "COALESCE(session_registrations.registered_at, session_registrations.created_at)".freeze

  scope :active, -> { where(status: [ :registered, :attended ]) }
  scope :missed, -> { where(status: MISSED_STATUSES) }
  # Still registered for a session that's active, whether or not it has happened yet
  scope :current, -> { registered.joins(:information_session).merge(InformationSession.active) }

  after_save :mark_volunteer_registered, if: -> { registered? && (previously_new_record? || saved_change_to_status?) }

  # Each volunteer's most recent current registration, by volunteer id
  def self.latest_by_volunteer(volunteer_ids)
    current.where(volunteer_id: volunteer_ids).preload(:information_session)
           .order(Arel.sql("#{SIGNED_UP_AT_SQL} DESC, session_registrations.id DESC"))
           .each_with_object({}) { |registration, latest| latest[registration.volunteer_id] ||= registration }
  end

  def signed_up_at
    registered_at || created_at
  end

  def status_label
    no_show? ? "No-show" : status.humanize
  end

  private

  def mark_volunteer_registered
    volunteer.mark_registered_for_info_session!
  end
end
