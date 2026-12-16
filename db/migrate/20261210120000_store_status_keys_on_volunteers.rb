class StoreStatusKeysOnVolunteers < ActiveRecord::Migration[8.1]
  # The numbers current_funnel_stage stored before it held a volunteer_statuses key
  STAGES = {
    0 => "inquiry",
    5 => "registered_for_info_session",
    1 => "application_eligible",
    2 => "application_sent",
    3 => "applied",
    4 => "deactivated"
  }.freeze

  def up
    add_missing_positions
    convert_stages(:string, STAGES, default: "inquiry")
    add_foreign_key :volunteers, :volunteer_statuses, column: :current_funnel_stage, primary_key: :key
  end

  def down
    remove_foreign_key :volunteers, column: :current_funnel_stage
    convert_stages(:integer, STAGES.invert, default: 0)
  end

  private

  def add_missing_positions
    return if column_exists?(:volunteer_statuses, :position)

    add_column :volunteer_statuses, :position, :integer
    cases = STAGES.values.map.with_index(1) { |key, position| "WHEN #{connection.quote(key)} THEN #{position}" }.join(" ")
    execute "UPDATE volunteer_statuses SET position = CASE key #{cases} ELSE #{STAGES.size + 1} END"
    change_column_null :volunteer_statuses, :position, false
  end

  def convert_stages(type, values, default:)
    cases = values.map { |from, to| "WHEN #{connection.quote(from)} THEN #{connection.quote(to)}" }.join(" ")

    change_column_default :volunteers, :current_funnel_stage, nil
    change_column :volunteers, :current_funnel_stage, type, using: "CASE current_funnel_stage #{cases} END"
    change_column_default :volunteers, :current_funnel_stage, default
  end
end
