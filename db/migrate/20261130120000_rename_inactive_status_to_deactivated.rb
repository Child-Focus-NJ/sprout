class RenameInactiveStatusToDeactivated < ActiveRecord::Migration[8.1]
  # Deactivated keeps Inactive's stored value (4), so volunteers' current status carries over as is.
  # Status history stores stage names, so past changes are relabeled rather than removed.
  def up
    relabel("Inactive", "Deactivated")
  end

  def down
    relabel("Deactivated", "Inactive")
  end

  private

  def relabel(from, to)
    from, to = connection.quote(from), connection.quote(to)
    execute <<~SQL
      UPDATE status_changes SET
        from_funnel_stage = CASE WHEN from_funnel_stage = #{from} THEN #{to} ELSE from_funnel_stage END,
        to_funnel_stage = CASE WHEN to_funnel_stage = #{from} THEN #{to} ELSE to_funnel_stage END
      WHERE #{from} IN (from_funnel_stage, to_funnel_stage)
    SQL
  end
end
