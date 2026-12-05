class SeedVolunteerStatuses < ActiveRecord::Migration[8.1]
  # Funnel order, which is the order the Volunteers tabs and the profile dropdown list them in
  STATUSES = {
    "inquiry" => "Inquiry",
    "registered_for_info_session" => "Registered for info session",
    "application_eligible" => "Application eligible",
    "application_sent" => "Application sent",
    "applied" => "Applied",
    "deactivated" => "Deactivated"
  }.freeze

  def up
    STATUSES.each do |key, name|
      VolunteerStatus.find_or_create_by!(key: key) { |status| status.name = name }
    end
  end

  def down
    VolunteerStatus.where(key: STATUSES.keys).delete_all
  end
end
