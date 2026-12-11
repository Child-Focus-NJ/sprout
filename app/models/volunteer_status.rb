# The statuses staff see, in funnel order. Volunteers store the key as their current_funnel_stage; the
# name is the wording on the Volunteers tabs, the profile status dropdown and status badges. Adding a
# row adds a status and changing a name renames it everywhere, with no code change.
class VolunteerStatus < ApplicationRecord
  validates :key, presence: true, uniqueness: true
  validates :name, presence: true, uniqueness: true
  validates :position, presence: true

  scope :ordered, -> { order(:position, :id) }

  # Status names by key in funnel order, e.g. { "inquiry" => "Inquiry", ... }
  def self.names
    ordered.pluck(:key, :name).to_h
  end
end
