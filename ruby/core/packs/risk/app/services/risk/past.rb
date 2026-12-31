# frozen_string_literal: true

module Risk
  # An earlier check, as later ones see it. seconds: when, as a Unix time;
  # turning hundreds of rows into Time objects took longer than reading them.
  # device_key and sale_id are read only where Windows says so. A Struct and
  # not Data, because each payment makes up to a hundred: half the time.
  Past = Struct.new(:operation, :action, :enforced, :outcome, :amount, :buyer_id, :counterparty_id, :card_key,
                    :device_key, :sale_id, :seconds) do
    def with(**changes) = self.class.new(**to_h, **changes)
    def card? = !card_key.nil?
    def declined? = outcome == "DECLINED"
    def stopped? = enforced && (action == "BLOCK" || (action == "HOLD" && !PAYMENTS.include?(operation)))
    def happened? = !stopped? && !declined?
  end
end
