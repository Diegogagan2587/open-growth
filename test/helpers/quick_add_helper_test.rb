require "test_helper"

class QuickAddHelperTest < ActionView::TestCase
  test "an expense origin without card-ending data is still available by name" do
    cash = Financial::Account.new(id: 1, name: "Cash", account_group: "asset", card_endings: nil)
    credit = Financial::Account.new(id: 2, name: "Credit", account_group: "liability", card_endings: [ "0123" ])
    financial_accounts = Struct.new(:assets, :liabilities).new([ cash ], [ credit ])
    account = Struct.new(:financial_accounts).new(financial_accounts)

    assert_equal [
      [ "💰 Cash", "asset_1" ],
      [ "💳 Credit", "liability_2", { data: { detail: "•••• 0123" } } ]
    ], quick_add_account_options(account, card_search: true)
  end
end
