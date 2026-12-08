# frozen_string_literal: true

class AddActualDistanceAndExternalIdToRoutes < ActiveRecord::Migration[7.1]
  def change
    add_column :routes, :actual_distance_meters, :float
    add_column :routes, :external_id, :string
    add_index :routes, :external_id
  end
end
