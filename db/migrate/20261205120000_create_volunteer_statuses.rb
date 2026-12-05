class CreateVolunteerStatuses < ActiveRecord::Migration[8.1]
  def change
    # One row per volunteer status. The key matches Volunteer's current_funnel_stage value;
    # the name is what staff see on the Volunteers tabs, the profile dropdown and status badges.
    create_table :volunteer_statuses do |t|
      t.string :key, null: false
      t.string :name, null: false

      t.timestamps
    end

    add_index :volunteer_statuses, :key, unique: true
    add_index :volunteer_statuses, :name, unique: true
  end
end
