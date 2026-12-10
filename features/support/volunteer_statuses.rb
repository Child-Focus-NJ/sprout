# frozen_string_literal: true

# The test database is loaded from db/schema.rb, and DatabaseCleaner empties it after each scenario,
# so add the volunteer statuses that db/migrate and db/seeds.rb create. Their names match the seeds.
Before do
  VolunteerStatus.insert_all(
    Volunteer::BUILT_IN_STAGES.map.with_index(1) { |key, position| { key: key, name: key.humanize, position: position } }
  )
end
