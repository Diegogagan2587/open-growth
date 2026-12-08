class AddCareerApplicationWorkflow < ActiveRecord::Migration[8.1]
  def change
    add_column :career_profiles, :applicant_name, :string
    add_column :career_profiles, :experience, :jsonb, default: {}, null: false
    %i[ask floor].each do |kind|
      add_column :career_profiles, :"salary_#{kind}_amount", :decimal, precision: 14, scale: 2
      add_column :career_profiles, :"salary_#{kind}_currency", :string
      add_column :career_profiles, :"salary_#{kind}_period", :string
    end
  end
end
