module QuickAddHelper
  ASSET_ICON = "💰".freeze
  LIABILITY_ICON = "💳".freeze

  def quick_add_account_options(account, card_search: false)
    return [] if account.blank?

    records = account.financial_accounts.assets.to_a + account.financial_accounts.liabilities.to_a
    records = records.uniq { |record| record.name.to_s.strip } unless card_search

    records.filter_map do |record|
      name = record.name.to_s.strip
      next if name.blank?

      icon = record.asset? ? ASSET_ICON : LIABILITY_ICON
      option = [ "#{icon} #{name}", "#{record.account_group}_#{record.id}" ]
      if card_search && record.card_endings.present?
        option << { data: { detail: record.card_endings.map { |ending| "•••• #{ending}" }.join(" · ") } }
      end
      option
    end
  end
end
