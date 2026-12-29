# frozen_string_literal: true

module Reports
  # Which accounts a shop's bookkeeping program keeps what in. Until the shop
  # says, the ones the program itself starts a new business with, where it has
  # such an account; "" where the shop has to choose.
  module Books
    TABLE = Sequel[:reports][:books]
    ACCOUNTS = %w[BALANCE SALES REFUNDS TIPS SHIPPING TAX GIFT_CARDS REWARDS FEES DISPUTES OTHER].freeze
    USUAL = {
      "XERO" => { "SALES" => "200", "REFUNDS" => "200", "SHIPPING" => "200", "TAX" => "820",
                  "REWARDS" => "200", "FEES" => "404" },
      "QUICKBOOKS" => { "BALANCE" => "jwallet balance", "SALES" => "Sales", "REFUNDS" => "Sales", "TIPS" => "Tips",
                        "SHIPPING" => "Sales", "TAX" => "Sales Tax Payable", "GIFT_CARDS" => "Gift cards",
                        "REWARDS" => "Discounts given", "FEES" => "jwallet fees", "DISPUTES" => "jwallet disputes",
                        "OTHER" => "jwallet other" }
    }.freeze
    LONGEST = 100

    module_function

    # {program:, accounts: {account => code or name}, untaxed:, saved:}. For
    # another program than the shop uses, what that one starts out with.
    def find(db, merchant_id, program: nil)
      row = db[TABLE].where(merchant_id: Merchants.find!(db, merchant_id)[:id]).first
      program ||= row ? row[:program] : "XERO"
      known!(program)
      return usual(program) unless row && row[:program] == program

      { program: row[:program], accounts: blank.merge(JSON.parse(row[:accounts])), untaxed: row[:untaxed], saved: true }
    end

    def save(db, merchant_id:, program:, accounts:, untaxed: "")
      known!(program)
      strange = accounts.keys - ACCOUNTS
      raise InvalidRequest, "there is no account #{strange.first}" if strange.any?

      accounts = blank.merge(accounts.transform_values { name!(it) })
      row = { program:, accounts: Sequel.cast(JSON.generate(accounts), :jsonb), untaxed: name!(untaxed),
              updated_at: Sequel.function(:now) }
      db[TABLE].insert_conflict(target: :merchant_id, update: row)
               .insert(merchant_id: Merchants.find!(db, merchant_id)[:id], **row)
      find(db, merchant_id)
    end

    def usual(program)
      { program:, accounts: blank.merge(USUAL.fetch(program)), untaxed: program == "XERO" ? "Tax Exempt" : "", saved: false }
    end

    def known!(program)
      raise InvalidRequest, "program must be one of #{USUAL.keys.join(', ')}" unless USUAL.key?(program)
    end

    def blank = ACCOUNTS.to_h { [it, ""] }

    def name!(text)
      text = text.to_s.strip
      fits = text.length <= LONGEST && !text.match?(/[[:cntrl:]]/)
      raise InvalidRequest, "an account's name is one line of at most #{LONGEST} letters" unless fits

      text
    end
    private_class_method :usual, :known!, :blank, :name!
  end
end
