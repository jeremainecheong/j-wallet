# frozen_string_literal: true

module Support
  # Who an email address belongs to, for other packs that meet one.
  module Address
    ACCOUNTS = Sequel[:identity][:buyer_accounts]
    USERS = Sequel[:accounts][:users]
    MEMBERSHIPS = Sequel[:accounts][:memberships]
    MERCHANTS = Sequel[:onboarding][:merchants]
    LIMIT = 10

    Owner = Data.define(:ref, :name)

    module_function

    # The buyers and shops with exactly this address, as this operator may see them.
    def owners(db, operator, email)
      buyers = db[ACCOUNTS].where(email:).select_map(:buyer_id)
      organisations = db[MEMBERSHIPS].where(user_id: db[USERS].where(email:).select(:id)).select(:organisation_id)
      shops = db[MERCHANTS].where(organisation_id: organisations).order(:created_at).limit(LIMIT).select_map(:id)
      directory = Directory.new(db)
      named(operator, "buyer", directory.buyers(buyers)) + named(operator, "merchant", directory.merchants(shops))
    end

    def named(operator, kind, known)
      known.map do |id, facts|
        # A shop's name is on its storefront; a buyer's is not.
        Owner.new(ref: Ref.new(kind:, id:), name: kind == "buyer" ? name(operator, facts[:name]) : facts[:name])
      end
    end

    # Names and addresses, shortened for staff whose role only looks.
    def name(operator, text) = full?(operator) ? text.to_s : Privacy.name(text)
    def email(operator, text) = full?(operator) ? text.to_s : Privacy.email(text)
    def full?(operator) = Jwallet::Policy.staff(operator["role"]).may?("customers.see_details")

    private_class_method :named, :full?
  end
end
