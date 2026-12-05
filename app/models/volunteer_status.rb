# The statuses staff see, in funnel order. Each key is one of Volunteer's current_funnel_stage values,
# which the funnel rules depend on; the name is the wording on the Volunteers tabs, the profile
# status dropdown and status badges, so renaming a status here renames it everywhere.
class VolunteerStatus < ApplicationRecord
  validates :key, presence: true, uniqueness: true, inclusion: { in: ->(_status) { Volunteer.current_funnel_stages.keys } }
  validates :name, presence: true, uniqueness: true

  scope :ordered, -> { order(:id) }

  # Status names by key in order, e.g. { "inquiry" => "Inquiry", ... }. A status missing from the
  # table is added, named after its key, so every volunteer's status always has a name.
  def self.names
    by_key = ordered.pluck(:key, :name).to_h
    missing = Volunteer.current_funnel_stages.keys - by_key.keys
    return by_key if missing.empty?

    missing.each { |key| find_or_create_by!(key: key) { |status| status.name = key.humanize } }
    ordered.pluck(:key, :name).to_h
  end
end
