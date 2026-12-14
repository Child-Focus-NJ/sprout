# The statuses staff see, in funnel order. Volunteers store the key as their current_funnel_stage; the
# name is the wording on the Volunteers tabs, the profile status dropdown and status badges. Adding a
# row adds a status and changing a name renames it everywhere, with no code change.
class VolunteerStatus < ApplicationRecord
  # The note category that sets this status, which shares its name
  has_one :note_category, foreign_key: :volunteer_status_key, primary_key: :key

  validates :key, presence: true, uniqueness: true
  validates :name, presence: true, uniqueness: true
  validates :position, presence: true
  validate :name_free_for_note_category, if: -> { note_category && will_save_change_to_name? }

  scope :ordered, -> { order(:position, :id) }

  after_update :rename_note_category, if: :saved_change_to_name?

  # Status names by key in funnel order, e.g. { "inquiry" => "Inquiry", ... }
  def self.names
    ordered.pluck(:key, :name).to_h
  end

  private

  def name_free_for_note_category
    return unless NoteCategory.where(name: name).where.not(id: note_category.id).exists?

    errors.add(:name, "is already used by another note category")
  end

  def rename_note_category
    note_category&.update!(name: name)
  end
end
