# Admin > Possible Duplicates gets its own admin-only feature, separate from the rest of System Management
class AddPossibleDuplicatesFeature < ActiveRecord::Migration[8.1]
  def up
    Feature.find_or_create_by!(key: "possible_duplicates") do |feature|
      feature.admin_only = true
      feature.description = "Merging possible duplicate volunteers or marking them not duplicates"
    end
  end

  def down
    Feature.where(key: "possible_duplicates").delete_all
  end
end
