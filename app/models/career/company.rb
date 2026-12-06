module Career
  class Company < ApplicationRecord
    belongs_to :account

    has_many :job_applications,
      class_name: "Career::JobApplication",
      foreign_key: :career_company_id,
      dependent: :destroy,
      inverse_of: :company

    validates :name, presence: true

    scope :for_account, ->(account) { where(account_id: account.id) }

    def self.find_or_create_by_name!(account, name)
      name = name.to_s.strip
      for_account(account).where("LOWER(name) = ?", name.downcase).first_or_create!(name: name)
    end
  end
end
