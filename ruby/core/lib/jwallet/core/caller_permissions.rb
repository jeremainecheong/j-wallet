# frozen_string_literal: true

module Jwallet
  module Core
    # Which service may call each gRPC method. A method that is missing here
    # is refused, and caller_permissions_spec fails until it is added, so
    # adding an RPC means deciding who may use it.
    module CallerPermissions
      # loadgen is the load and chaos test client. Give it a token only on
      # stacks that hold test money.
      # shadow tries a new version on what core is asked (bin/shadow) and has a token only while it does.
      CALLERS = %w[edge_api orchestrator loadgen shadow].freeze
      # Built and tested, but no service calls it yet.
      NOBODY = [].freeze

      METHODS = {
        "AccountsService" => {
          %w[start_team_sign_in verify_team_sign_in authenticate_session list_sessions revoke_session get_profile
             rename_user create_organisation rename_organisation get_team change_member_role remove_member
             create_invite revoke_invite preview_invite accept_invite list_team_api_keys create_team_api_key
             roll_team_api_key revoke_team_api_key list_audit_events record_audit_event] => %w[edge_api]
        },
        "BankTopupsService" => {
          %w[start_bank_topup] => %w[edge_api loadgen],
          %w[remove_bank_account get_bank_funding set_auto_topup turn_off_auto_topup] => %w[edge_api],
          %w[record_bank_account run_bank_topup_sweep] => %w[orchestrator]
        },
        "BillingService" => {
          %w[list_plans get_billing get_merchant_rates list_billing_invoices set_merchant_rates] => %w[edge_api],
          %w[get_plan_change get_billing_refs record_billing_customer record_checkout_session apply_subscription_snapshot
             apply_invoice_snapshot list_usage_charges record_usage_charge list_accounts_to_sync] => %w[orchestrator],
          %w[roll_up_usage] => %w[orchestrator loadgen]
        },
        "BuyersService" => {
          %w[start_sign_in verify_sign_in get_buyer_account find_buyer_by_email sign_out_everywhere
             list_saved_payment_methods get_saved_payment_method set_default_payment_method
             remove_saved_payment_method] => %w[edge_api],
          %w[get_card_setup record_stripe_customer record_saved_payment_method] => %w[orchestrator]
        },
        "CardPaymentsService" => {
          %w[start_card_payment] => %w[edge_api loadgen],
          %w[get_card_payment] => %w[edge_api orchestrator loadgen],
          %w[apply_payment_intent mark_outcome_unknown fail_card_payment apply_stripe_event] => %w[orchestrator],
          %w[request_capture] => NOBODY,
          %w[void_card_authorization] => %w[edge_api]
        },
        "CustomersService" => {
          %w[list_customers get_customer set_lapsed_days add_customer_note remove_customer_note list_campaigns
             send_customer_message set_automatic_message stop_automatic_message get_shop_consent list_shop_consents
             set_shop_consent answer_by_stop_code] => %w[edge_api],
          %w[run_customer_messages] => %w[orchestrator]
        },
        "LedgerLogService" => {
          %w[get_ledger_log get_ledger_log_proof get_receipt] => %w[edge_api]
        },
        "PrepaidService" => {
          %w[list_credits use_prepaid pay_with_prepaid] => %w[edge_api]
        },
        "DealsService" => {
          %w[create_deal list_deals stop_deal list_shop_deals list_buyer_shops buy_deal] => %w[edge_api]
        },
        "GiftCardsService" => {
          %w[get_gift_shop set_gift_shop get_gift_results get_gift_seller buy_gift_card get_gift_card get_sold_gift_card
             claim_gift_card use_gift_card remove_gift_cards] => %w[edge_api]
        },
        "DiscountsService" => {
          %w[create_discount list_discounts stop_discount apply_discount remove_discount] => %w[edge_api]
        },
        "DisputesService" => {
          %w[apply_stripe_dispute record_dispute_submission record_dispute_acceptance add_dispute_note] => %w[orchestrator],
          %w[get_dispute] => %w[edge_api orchestrator],
          %w[list_disputes save_dispute_evidence] => %w[edge_api]
        },
        "EmailsService" => {
          %w[list_email_preferences set_email_preference list_demo_inbox get_demo_email] => %w[edge_api]
        },
        # The staff calls also need an operator's session, and their role decides.
        "FeaturesService" => {
          %w[list_features get_feature change_feature get_missing_features] => %w[edge_api]
        },
        "FundingService" => {
          %w[plan_funding get_funding_plan] => NOBODY,
          %w[approve_funding_plan execute_funding_plan start_topup] => %w[edge_api loadgen],
          %w[get_topup] => %w[edge_api],
          %w[expire_funding_plans] => %w[orchestrator]
        },
        "FundsService" => {
          %w[get_merchant_balances] => %w[edge_api loadgen],
          %w[place_hold release_hold] => %w[loadgen],
          %w[list_holds] => %w[edge_api],
          %w[set_reserve_policy] => NOBODY,
          %w[run_releases] => %w[orchestrator loadgen]
        },
        # The staff calls also need an operator's session, and their role decides.
        "HelpDeskService" => {
          %w[ask_for_help open_help_link reply_by_link list_help_requests get_help_request answer_help_request
             close_help_request] => %w[edge_api]
        },
        "IdentityService" => {
          %w[get_buyer_identity submit_buyer_profile start_verification] => %w[edge_api],
          %w[get_verification_request record_verification_session apply_verification_snapshot] => %w[orchestrator],
          %w[find_buyer_by_session restrict_buyer lift_buyer_restriction] => NOBODY,
          %w[verify_buyer_for_test] => %w[edge_api loadgen]
        },
        "LocationsService" => {
          %w[list_locations save_location close_location] => %w[edge_api]
        },
        "InvoicesService" => {
          %w[create_invoice get_invoice list_invoices get_invoice_summary update_invoice discard_invoice send_invoice
             cancel_invoice reschedule_invoice remind_invoice record_invoice_payment remove_invoice_payment
             get_invoice_settings set_invoice_settings resolve_invoice open_invoice_order accept_quote
             decline_quote] => %w[edge_api],
          %w[run_invoice_reminders] => %w[orchestrator]
        },
        "MerchantsService" => {
          %w[create_merchant create_api_key] => %w[edge_api loadgen],
          %w[authenticate_api_key] => %w[edge_api],
          # The dashboard uses revoke_team_api_key, which checks roles.
          %w[revoke_api_key] => NOBODY
        },
        "MoneyRequestsService" => {
          %w[create_ask list_asks list_incoming get_money_request pay_money_request decline_money_request
             remind_money_request close_money_requests list_blocked_requesters unblock_requester] => %w[edge_api]
        },
        "OnboardingService" => {
          %w[submit_application get_onboarding] => %w[edge_api],
          %w[get_connected_account_request record_connected_account apply_account_snapshot
             find_merchant_by_account] => %w[orchestrator],
          %w[restrict_product lift_restriction] => NOBODY,
          %w[verify_for_test] => %w[edge_api loadgen]
        },
        "OperatorsService" => {
          %w[sign_in_operator authenticate_operator sign_out_operator] => %w[edge_api]
        },
        "OrdersService" => {
          %w[create_order pay_with_wallet] => %w[edge_api loadgen],
          %w[get_order list_orders capture_order] => %w[edge_api]
        },
        "PasskeysService" => {
          %w[start_passkey_setup add_passkey start_passkey_sign_in verify_passkey list_passkeys remove_passkey] => %w[edge_api]
        },
        "PaymentLinksService" => {
          %w[create_payment_link get_payment_link list_payment_links update_payment_link resolve_payment_link
             open_payment_link_order] => %w[edge_api]
        },
        "PayoutsService" => {
          %w[create_payout] => %w[orchestrator loadgen],
          %w[request_payout] => %w[edge_api loadgen],
          %w[list_due_payouts record_payout_transfer record_payout_sent mark_payout_paid
             mark_payout_failed downgrade_payout release_payout get_payout] => %w[orchestrator],
          %w[list_payouts explain_payout list_payout_transactions get_payout_options set_payout_schedule] => %w[edge_api]
        },
        # The staff calls also need an operator's session, and their role decides.
        "PersonalDataService" => {
          %w[get_personal_data start_personal_data_action download_personal_data schedule_account_deletion
             cancel_account_deletion get_data_cleanup look_up_deleted_account] => %w[edge_api],
          %w[sweep_personal_data record_deleted_at_stripe] => %w[orchestrator]
        },
        "PushService" => {
          %w[get_push_settings save_push_device remove_push_device set_push_preference] => %w[edge_api]
        },
        "RefundsService" => {
          %w[create_refund] => %w[edge_api loadgen],
          %w[get_refund list_refunds] => %w[edge_api],
          %w[attach_stripe_refund complete_card_refund fail_card_refund] => %w[orchestrator]
        },
        "RewardsService" => {
          %w[get_rewards set_reward_program end_reward_program list_buyer_rewards get_order_reward
             get_earned_reward claim_reward] => %w[edge_api],
          %w[expire_rewards] => %w[orchestrator]
        },
        # Each call also needs an operator's session, and their role decides.
        "StatusService" => {
          %w[get_status open_incident update_incident] => %w[edge_api],
          %w[record_status_check] => %w[orchestrator]
        },
        "SupportService" => {
          %w[find_customers get_customer stop_product allow_product] => %w[edge_api]
        },
        "StaffService" => {
          %w[list_staff save_staff remove_staff get_staff_settings set_staff_settings list_shifts save_shift
             delete_shift] => %w[edge_api]
        },
        "SubscriptionsService" => {
          %w[create_subscription_plan get_subscription_plan list_subscription_plans update_subscription_plan list_subscriptions
             get_subscription_results get_subscription change_subscription get_subscription_offer start_subscription
             list_buyer_subscriptions set_subscription_payment pay_subscription use_subscription
             list_subscription_uses undo_subscription_use list_subscription_switches switch_subscription] => %w[edge_api],
          %w[run_subscriptions] => %w[orchestrator]
        },
        "RiskService" => {
          %w[decide_risk_review add_risk_entry remove_risk_entry try_risk_rule add_risk_rule remove_risk_rule
             get_shop_protection update_shop_protection] => %w[edge_api]
        },
        "SavingsService" => {
          %w[list_pots update_pot close_pot set_round_ups turn_off_round_ups move_round_ups] => %w[edge_api],
          %w[create_pot get_pot move_pot_money] => %w[edge_api loadgen],
          %w[run_round_ups] => %w[orchestrator]
        },
        "SpendingService" => {
          %w[get_spending set_budget] => %w[edge_api],
          %w[check_budgets] => %w[orchestrator]
        },
        "SchedulesService" => {
          %w[list_schedules create_schedule update_schedule change_schedule] => %w[edge_api],
          %w[run_schedules warn_schedules] => %w[orchestrator]
        },
        "ReportsService" => {
          %w[get_sales_report get_statement get_journal get_books save_books get_report_emails set_report_emails
             list_report_entries get_report_calendar set_report_time_zone] => %w[edge_api],
          %w[build_reports] => %w[orchestrator loadgen],
          %w[send_report_emails] => %w[orchestrator]
        },
        "TapeService" => {
          %w[read_tape] => %w[shadow]
        },
        "TaxService" => {
          %w[get_tax_settings update_tax_settings save_tax_rate archive_tax_rate] => %w[edge_api]
        },
        "StoreService" => {
          %w[resolve_store place_store_order resolve_store_order] => %w[edge_api loadgen],
          %w[get_store save_store pause_store set_store_prep list_store_queue list_closed_store_orders move_store_order
             cancel_store_order] => %w[edge_api]
        },
        "TillService" => {
          %w[get_till set_till_tips save_till_item archive_till_item set_till_item_stock add_product_photo
             get_product_photo create_till_sale get_till_sale list_till_sales
             cancel_till_sale get_till_day resolve_till_sale open_till_order
             list_till_registers save_till_register close_till_register
             sign_in_till sign_out_till clock_till get_till_people
             get_open_till_day close_till_day get_till_closing list_till_closings] => %w[edge_api]
        },
        "WalletService" => {
          %w[open_wallet get_balance transfer fund_for_test] => %w[edge_api loadgen],
          %w[list_activity list_statements] => %w[edge_api]
        },
        "WebhookEndpointsService" => {
          %w[create_webhook_endpoint] => %w[edge_api loadgen],
          %w[get_webhook_endpoint list_webhook_endpoints disable_webhook_endpoint list_webhook_deliveries
             resend_webhook_event resend_failed_webhook_events send_test_webhook_event
             get_webhook_delivery] => %w[edge_api]
        }
      }.freeze

      # {"OrdersService" => {"get_order" => ["edge_api"]}}
      BY_METHOD = METHODS.transform_values do |groups|
        groups.flat_map { |names, callers| names.map { |name| [name, callers] } }.to_h.freeze
      end.freeze

      module_function

      # service: the full gRPC name, jwallet.core.v1.OrdersService
      def allowed?(caller, service, method)
        BY_METHOD.dig(service.delete_prefix("jwallet.core.v1."), method.to_s)&.include?(caller) || false
      end
    end
  end
end
