class Financial::Loan::BillActivation
  Result = Struct.new(:success?, :error_message, :entry, keyword_init: true)

  def self.create(loan:, expense: nil, category: nil, description: nil, entry_date: nil)
    date = Date.iso8601(entry_date.to_s) unless expense
    entry = nil

    loan.with_lock do
      if loan.lifecycle_status != "simulated"
        loan.errors.add(:lifecycle_status, "must be simulated before activation")
        raise ActiveRecord::RecordInvalid, loan
      end
      if loan.disbursement_fee_amount.positive?
        loan.errors.add(:base, "Remove the withdrawal / transfer fee before activating with a bill expense")
        raise ActiveRecord::RecordInvalid, loan
      end

      if expense
        expense.with_lock do
          unless expense.unlinked_liability_charge? && loan.matches_activation_expense?(expense)
            loan.errors.add(:base, "select an unlinked expense on this loan liability for the full principal")
            raise ActiveRecord::RecordInvalid, loan
          end
          expense.update!(financial_loan: loan)
        end
        entry = expense
      else
        unless category&.account_id == loan.account_id
          loan.errors.add(:base, "select a category in this account")
          raise ActiveRecord::RecordInvalid, loan
        end
        entry = Financial::Entry.create!(
          account: loan.account, financial_loan: loan, financial_liability: loan.liability,
          entry_type: "liability_charge", entry_date: date, amount: loan.principal_amount,
          description: description, category: category
        )
      end

      loan.update!(activation_expense_entry: entry, destination_asset: nil, destination_liability: nil, lifecycle_status: "active")
    end

    Result.new(success?: true, entry: entry)
  rescue Date::Error
    Result.new(success?: false, error_message: "Enter a valid expense date")
  rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotUnique => error
    Result.new(success?: false, error_message: error.message)
  end
end
