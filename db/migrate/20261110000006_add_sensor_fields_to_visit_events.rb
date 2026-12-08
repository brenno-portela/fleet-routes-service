# frozen_string_literal: true

class AddSensorFieldsToVisitEvents < ActiveRecord::Migration[7.1]
  def change
    add_column :visit_events, :accuracy_meters, :float
    add_column :visit_events, :speed_mps, :float
  end
end
