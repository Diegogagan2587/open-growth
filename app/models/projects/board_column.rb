# frozen_string_literal: true

class Projects::BoardColumn < ApplicationRecord
  self.table_name = "project_board_columns"

  belongs_to :project, inverse_of: :board_columns
  belongs_to :account
  has_many :tasks, inverse_of: :board_column, dependent: :restrict_with_error

  normalizes :name, with: ->(name) { name.strip }

  before_validation :set_defaults, on: :create

  validates :name, presence: true, length: { maximum: 60 }, uniqueness: { scope: :project_id }
  validates :position, numericality: { only_integer: true, greater_than: 0 }
  validate :account_matches_project

  private

  def set_defaults
    return unless project

    self.account ||= project.account
    self.position ||= project.board_columns.maximum(:position).to_i + 1
  end

  def account_matches_project
    errors.add(:account, :invalid) if project && project.account_id != account_id
  end
end
