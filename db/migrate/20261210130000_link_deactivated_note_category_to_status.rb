class LinkDeactivatedNoteCategoryToStatus < ActiveRecord::Migration[8.1]
  # A note category can set a volunteer status. The Deactivated category sets the Deactivated status
  # and takes its name, so the note history and the status use one name.
  def up
    add_column :note_categories, :volunteer_status_key, :string
    add_index :note_categories, :volunteer_status_key, unique: true
    add_foreign_key :note_categories, :volunteer_statuses, column: :volunteer_status_key, primary_key: :key

    execute <<~SQL
      UPDATE note_categories SET volunteer_status_key = 'deactivated'
      WHERE key = 'deactivated' AND EXISTS (SELECT 1 FROM volunteer_statuses WHERE key = 'deactivated')
    SQL
    # Skipped if another category already has the status's name, since category names are unique
    execute <<~SQL
      UPDATE note_categories SET name = volunteer_statuses.name, updated_at = CURRENT_TIMESTAMP
      FROM volunteer_statuses
      WHERE note_categories.volunteer_status_key = volunteer_statuses.key
        AND note_categories.name <> volunteer_statuses.name
        AND NOT EXISTS (SELECT 1 FROM note_categories other WHERE other.name = volunteer_statuses.name)
    SQL
  end

  def down
    remove_foreign_key :note_categories, column: :volunteer_status_key
    remove_column :note_categories, :volunteer_status_key
  end
end
