require "test_helper"

class Financial::ReconciliationDraftTest < ActiveSupport::TestCase
  setup do
    @household = accounts(:one)
    @owner = account_memberships(:one)
    @instrument = Financial::Asset.create!(account: @household, name: "Synthetic bank", account_type: "checking")
  end

  test "draft retries and rejection leave the ledger alone" do
    assert_no_difference("Financial::Entry.count") do
      draft = import
      assert_equal draft, import
      row = draft.rows.first
      draft.reject!(row, owner: @owner, revision: row.lock_version)
      assert_equal "rejected", row.reload.status
    end
  end

  test "single approval applies the corrected row and leaves nineteen pending" do
    draft = import(count: 20)
    row = draft.rows.first
    draft.revise!(row, owner: @owner, revision: row.lock_version,
      bank: row.bank.merge("amount" => "22.45"),
      proposal: row.proposal.merge("changes" => row.proposal.fetch("changes").merge("amount" => "22.45")))
    assert_difference("Financial::Entry.count", 1) do
      review = draft.review(row.reload)
      draft.approve!(row, owner: @owner, review: review.fetch(:version), mxn_confirmed: true)
      draft.approve!(row, owner: @owner, review: review.fetch(:version), mxn_confirmed: true)
    end
    assert_equal 19, draft.rows.where(status: "pending").count
    assert_equal "22.45", row.reload.audit.dig("after", "amount")
    assert_equal "12.45", row.original_bank.fetch("amount")
  end

  test "an entry edited since review cannot be corrected" do
    entry = Financial::Entry.create!(account: @household, financial_account: @instrument,
      entry_type: "inflow", description: "Old", entry_date: "2026-12-01", amount: "12.45")
    draft = import(proposal: { action: "correct", entry_id: entry.id, entry_version: entry.updated_at.iso8601(6),
      changes: { description: "Proposed" } })
    row = draft.rows.first
    review = draft.review(row)
    entry.update!(description: "Concurrent edit")
    assert_raises(Financial::ReconciliationDraft::Conflict) do
      draft.approve!(row, owner: @owner, review: review.fetch(:version), mxn_confirmed: true)
    end
    assert_equal "Concurrent edit", entry.reload.description
    assert_equal "pending", row.reload.status
  end

  test "a card payment creates one entry and can be linked from the card statement" do
    card = Financial::Liability.create!(account: @household, name: "Synthetic card", account_type: "credit_card")
    changes = { entry_type: "liability_payment", entry_date: "2026-12-01", description: "Synthetic payment",
      amount: "12.45", financial_account_id: @instrument.id, financial_liability_id: card.id }
    card_draft = import(instrument: card, key: "card", kind: "card_payment", direction: "credit",
      proposal: { action: "create", changes: changes })
    incoming = card_draft.rows.first
    assert_not card_draft.review(incoming).fetch(:approvable)

    source_draft = import(kind: "card_payment", direction: "debit", proposal: { action: "create", changes: changes })
    assert_difference("Financial::Entry.count", 1) do
      approve(source_draft, source_draft.rows.first)
    end

    payment = Financial::Entry.find(source_draft.rows.first.applied_entry_id)
    card_draft.revise!(incoming, owner: @owner, revision: incoming.lock_version, bank: incoming.bank,
      proposal: { action: "link", entry_id: payment.id, entry_version: payment.updated_at.iso8601(6) })
    assert_no_difference("Financial::Entry.count") do
      approve(card_draft, incoming.reload)
    end
    assert_equal payment.id, incoming.reload.applied_entry_id
  end

  test "same bank reference blocks another approval but same day and amount can be distinct" do
    first = import
    approve(first, first.rows.first)
    reimport = import(key: "another-submission")
    assert_not reimport.review(reimport.rows.first).fetch(:approvable)

    second = import(key: "separate-purchase", reference: "bank-distinct")
    row = second.rows.first
    assert_equal :possible_duplicate, second.review(row).fetch(:classification)
    assert_raises(Financial::ReconciliationDraft::Conflict) { approve(second, row) }
    assert_difference("Financial::Entry.count", 1) { approve(second, row, distinct: true) }
  end

  test "identical reference-less rows can be distinct occurrences but an identical reimport is blocked" do
    draft = import(count: 2, reference: nil)
    first, second = draft.rows.to_a
    assert_difference("Financial::Entry.count", 2) do
      approve(draft, first)
      approve(draft, second, distinct: true)
    end
    repeat = import(count: 2, key: "reimport", reference: nil)
    assert repeat.rows.none? { |row| repeat.review(row).fetch(:approvable) }
  end

  private

  def approve(draft, row, distinct: false)
    draft.approve!(row, owner: @owner, review: draft.review(row).fetch(:version), mxn_confirmed: true, distinct: distinct)
  end

  def import(count: 1, proposal: nil, instrument: @instrument, key: "synthetic", kind: "ordinary",
    direction: "credit", reference: :generated)
    Financial::ReconciliationDraft.import!(account: @household, instrument_id: instrument.id,
      from: "2026-12-01", to: "2026-12-15", currency: "MXN", idempotency_key: key,
      rows: Array.new(count) { |index|
        { bank: { date: "2026-12-01", description: "Synthetic deposit", amount: "12.45", direction: direction,
            kind: kind, reference: reference == :generated ? "bank-#{index}" : reference },
          proposal: proposal || { action: "create", changes: { entry_type: "inflow", entry_date: "2026-12-01",
            description: "Synthetic deposit", amount: "12.45", financial_account_id: @instrument.id } } }
      })
  end
end
