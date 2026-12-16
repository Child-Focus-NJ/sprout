# frozen_string_literal: true

# The test database is loaded from db/schema.rb, which skips the data migration and seeds that
# create the volunteer statuses, so add them before each example. Their names match the seeds.
RSpec.configure do |config|
  config.before do
    VolunteerStatus.insert_all(
      Volunteer::BUILT_IN_STAGES.map.with_index(1) { |key, position| { key: key, name: key.humanize, position: position } }
    )
  end
end
