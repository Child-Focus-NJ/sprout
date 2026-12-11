class NoteCategory < ApplicationRecord
  DEFAULT_KEY = "note".freeze
  SESSION_OUTCOME_KEYS = %w[attended_info_session no_show rescheduled cancelled].freeze

  has_many :notes
  belongs_to :volunteer_status, foreign_key: :volunteer_status_key, primary_key: :key, optional: true

  validates :name, presence: true, uniqueness: true
  validate :name_free_for_volunteer_status, if: -> { volunteer_status && will_save_change_to_name? }

  after_update :rename_volunteer_status, if: -> { volunteer_status && saved_change_to_name? }
  before_destroy :prevent_removing_built_in
  before_destroy :move_notes_to_default

  scope :ordered, -> { order(:id) }
  scope :plain, -> { where(key: nil).or(where(key: DEFAULT_KEY)) }

  def self.default
    find_or_create_by!(key: DEFAULT_KEY) { |category| category.name = "Note" }
  end

  def built_in?
    key.present?
  end

  def session_outcome?
    SESSION_OUTCOME_KEYS.include?(key)
  end

  def rescheduled?
    key == "rescheduled"
  end

  def sets_status?
    volunteer_status_key.present?
  end

  def updates_records?
    session_outcome? || sets_status?
  end

  private

  def name_free_for_volunteer_status
    return unless VolunteerStatus.where(name: name).where.not(key: volunteer_status_key).exists?

    errors.add(:name, "is already used by another volunteer status")
  end

  def rename_volunteer_status
    volunteer_status.update!(name: name) unless volunteer_status.name == name
  end

  def prevent_removing_built_in
    return unless built_in?

    errors.add(:base, "#{name} is built in and can't be removed")
    throw :abort
  end

  def move_notes_to_default
    return unless notes.exists?

    notes.update_all(note_category_id: self.class.default.id, updated_at: Time.current)
  end
end
