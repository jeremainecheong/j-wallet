<?php
/**
 * From a WooCommerce order to a jwallet order and back.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

/** An order is paid only when jwallet, asked directly, says so. */
class JWallet_Payments {
	const CURRENCIES = array( 'USD' => 2 );
	const ORDER      = '_jwallet_order';    // The jwallet order the buyer is sent to. Earlier ones are kept beside it.
	const EVERY      = '_jwallet_orders';
	const MODE       = '_jwallet_mode';

	/**
	 * An amount in cents.
	 *
	 * @param string|float $amount   As WooCommerce has it.
	 * @param string       $currency Three letters.
	 */
	public static function minor( $amount, $currency ) {
		$decimals = isset( self::CURRENCIES[ $currency ] ) ? self::CURRENCIES[ $currency ] : 2;
		return (int) round( (float) $amount * pow( 10, $decimals ) );
	}

	/**
	 * Cents back to an amount.
	 *
	 * @param int    $minor    Cents.
	 * @param string $currency Three letters.
	 */
	public static function major( $minor, $currency ) {
		$decimals = isset( self::CURRENCIES[ $currency ] ) ? self::CURRENCIES[ $currency ] : 2;
		return number_format( $minor / pow( 10, $decimals ), $decimals, '.', '' );
	}

	/**
	 * The jwallet order a buyer pays for this order. The same one again when nothing changed.
	 *
	 * @param WC_Order $order Order.
	 * @return array
	 * @throws JWallet_Error When jwallet refuses it or does not answer.
	 */
	public static function begin( $order ) {
		$mode     = JWallet_Account::mode();
		$currency = $order->get_currency();
		$amount   = self::minor( $order->get_total(), $currency );
		$api      = JWallet_Account::api( $mode );
		$current  = $order->get_meta( self::ORDER );
		if ( $current && $order->get_meta( self::MODE ) === $mode ) {
			$found = $api->get( '/v1/orders/' . rawurlencode( $current ) );
			if ( self::price( $found ) === $amount && in_array( $found['status'], array( 'created', 'completed' ), true ) ) {
				return $found;
			}
		}
		$back = self::return_url( $order );
		$body = array(
			'amount'             => $amount,
			'currency'           => strtolower( $currency ),
			/* translators: %s: order number */
			'merchant_reference' => sprintf( __( 'Order %s', 'jwallet-for-woocommerce' ), $order->get_order_number() ),
		);
		if ( self::can_return_to( $back ) ) {
			$body['return_url'] = $back;
		}
		// The nth time this order is sent to be paid. A lost answer leaves n as it was, so asking again finds the same order.
		$nth  = count( $order->get_meta( self::EVERY, false ) );
		$key  = 'woo-' . hash( 'sha256', $order->get_order_key() . '|' . home_url() . '|' . $nth . '|' . wp_json_encode( $body ) );
		$made = $api->post( '/v1/orders', $body, $key );
		$order->update_meta_data( self::ORDER, $made['id'] );
		$order->add_meta_data( self::EVERY, $made['id'] );
		$order->update_meta_data( self::MODE, $mode );
		$order->save();
		return $made;
	}

	/**
	 * Where the buyer lands after paying: we look at the payment, then show the thank-you page.
	 *
	 * @param WC_Order $order Order.
	 */
	public static function return_url( $order ) {
		return add_query_arg(
			array(
				'order' => $order->get_id(),
				'key'   => $order->get_order_key(),
			),
			WC()->api_request_url( 'jwallet_return' )
		);
	}

	/**
	 * Whether jwallet will send buyers there: https, or a developer's own machine.
	 *
	 * @param string $url Address.
	 */
	public static function can_return_to( $url ) {
		$parts = wp_parse_url( $url );
		return 'https' === $parts['scheme'] || in_array( $parts['host'], array( 'localhost', '127.0.0.1' ), true );
	}

	/** The buyer is back from the checkout. */
	public static function welcome_back() {
		// The order's own key is what lets a buyer see it, as on WooCommerce's pages.
		$id    = isset( $_GET['order'] ) ? absint( $_GET['order'] ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		$key   = isset( $_GET['key'] ) ? sanitize_text_field( wp_unslash( $_GET['key'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		$order = $id ? wc_get_order( $id ) : false;
		if ( ! $order instanceof WC_Order || ! hash_equals( $order->get_order_key(), $key ) || ! $order->get_meta( self::ORDER ) ) {
			wp_safe_redirect( wc_get_checkout_url() );
			exit;
		}
		try {
			$order = self::settle( $id );
		} catch ( JWallet_Error $error ) {
			// The money is safe and the message about it is on its way, so do not send a buyer who paid back to pay.
			JWallet_Account::log( "Order {$id}: could not look at the payment when the buyer came back: {$error->getMessage()}" );
			wp_safe_redirect( $order->get_checkout_order_received_url() );
			exit;
		}
		wp_safe_redirect( $order->needs_payment() ? $order->get_checkout_payment_url() : $order->get_checkout_order_received_url() );
		exit;
	}

	/**
	 * Looks at the payment and moves the order along. Any number of times, by anyone, does it once.
	 *
	 * @param int    $id   WooCommerce order.
	 * @param string $paid The jwallet order to look at. The current one, unless a message named another.
	 * @param string $mode The mode that one is in, when a message said so.
	 * @return WC_Order
	 * @throws JWallet_Error When jwallet does not answer.
	 */
	public static function settle( $id, $paid = '', $mode = '' ) {
		return self::alone(
			$id,
			static function ( $order ) use ( $paid, $mode ) {
				$api     = $mode ? JWallet_Account::api( $mode ) : self::api( $order );
				$jwallet = $api->get( '/v1/orders/' . rawurlencode( $paid ? $paid : $order->get_meta( self::ORDER ) ) );
				if ( 'completed' === $jwallet['status'] ) {
					self::take( $order, $jwallet, $mode ? $mode : $order->get_meta( self::MODE ) );
				}
				return $order;
			}
		);
	}

	/**
	 * The client an order was paid with, whichever mode the shop is in by now.
	 *
	 * @param WC_Order $order Order.
	 */
	public static function api( $order ) {
		return JWallet_Account::api( 'live' === $order->get_meta( self::MODE ) ? 'live' : 'test' );
	}

	/**
	 * A payment arrived for an order.
	 *
	 * @param WC_Order $order   Order.
	 * @param array    $jwallet The completed jwallet order.
	 * @param string   $mode    The mode it was paid in.
	 */
	private static function take( $order, array $jwallet, $mode ) {
		$payment = $jwallet['payment'];
		$seen    = array_column( $order->get_meta( '_jwallet_payments', false ), 'value' );
		if ( in_array( $payment, $seen, true ) ) {
			return;
		}
		$order->add_meta_data( '_jwallet_payments', $payment );
		$currency = strtoupper( $jwallet['currency'] );
		$money    = self::major( $jwallet['amount'], $currency ) . ' ' . $currency;
		if ( $order->is_paid() || $order->has_status( 'refunded' ) ) {
			/* translators: 1: amount, 2: jwallet order */
			$order->add_order_note( sprintf( __( 'This order was paid twice. jwallet also took %1$s in order %2$s. Refund that one in the jwallet dashboard.', 'jwallet-for-woocommerce' ), $money, $jwallet['id'] ) );
			$order->save();
			return;
		}
		$order->update_meta_data( self::ORDER, $jwallet['id'] );
		$order->update_meta_data( self::MODE, $mode );
		if ( self::minor( $order->get_total(), $order->get_currency() ) !== self::price( $jwallet ) || $order->get_currency() !== $currency ) {
			$order->set_transaction_id( $payment );
			/* translators: %s: amount */
			$order->update_status( 'on-hold', sprintf( __( 'jwallet took %s, which is not the order\'s total. The order may have changed while it was being paid. Check it before you ship.', 'jwallet-for-woocommerce' ), $money ) );
			return;
		}
		self::take_off( $order, $jwallet, $currency );
		if ( 'live' !== $mode ) {
			$order->add_order_note( __( 'Paid in jwallet test mode. No money moved.', 'jwallet-for-woocommerce' ) );
		}
		$order->payment_complete( $payment );
	}

	/**
	 * What we asked for, before any code the buyer used at the checkout.
	 *
	 * @param array $jwallet jwallet order.
	 */
	private static function price( array $jwallet ) {
		return $jwallet['amount'] + ( isset( $jwallet['discount']['amount'] ) ? $jwallet['discount']['amount'] : 0 );
	}

	/**
	 * A discount code used at the checkout becomes a line on the order, so its total is what was paid.
	 *
	 * @param WC_Order $order    Order.
	 * @param array    $jwallet  The completed jwallet order.
	 * @param string   $currency Three letters.
	 */
	private static function take_off( $order, array $jwallet, $currency ) {
		if ( empty( $jwallet['discount']['amount'] ) ) {
			return;
		}
		$off  = '-' . self::major( $jwallet['discount']['amount'], $currency );
		$line = new WC_Order_Item_Fee();
		/* translators: %s: discount code */
		$line->set_name( sprintf( __( 'Code %s', 'jwallet-for-woocommerce' ), sanitize_text_field( $jwallet['discount']['code'] ) ) );
		$line->set_tax_status( 'none' );
		$line->set_amount( $off );
		$line->set_total( $off );
		$order->add_item( $line );
		$order->set_total( self::major( $jwallet['amount'], $currency ) );
		$order->save();
	}

	/**
	 * Before WooCommerce gives up on an unpaid order: was it paid after all?
	 *
	 * @param bool     $cancel What would happen.
	 * @param WC_Order $order  Order.
	 */
	public static function look_before_cancelling( $cancel, $order ) {
		if ( ! $cancel || 'jwallet' !== $order->get_payment_method() || ! $order->get_meta( self::ORDER ) ) {
			return $cancel;
		}
		try {
			return self::settle( $order->get_id() )->needs_payment();
		} catch ( JWallet_Error $error ) {
			return ! $error->is_unknown(); // Next time.
		}
	}

	/**
	 * The WooCommerce order a jwallet order was made for, or 0.
	 *
	 * @param string $jwallet jwallet order.
	 */
	public static function find( $jwallet ) {
		return self::first( self::EVERY, $jwallet );
	}

	/**
	 * The WooCommerce order a payment paid for, or 0.
	 *
	 * @param string $payment jwallet payment.
	 */
	public static function find_by_payment( $payment ) {
		return self::first( '_jwallet_payments', $payment );
	}

	/**
	 * First order with this meta.
	 *
	 * @param string $key   Meta key.
	 * @param string $value Its value.
	 */
	private static function first( $key, $value ) {
		if ( ! is_string( $value ) || '' === $value ) {
			return 0;
		}
		$ids = wc_get_orders(
			array(
				'limit'      => 1,
				'return'     => 'ids',
				'type'       => 'shop_order',
				'status'     => array_keys( wc_get_order_statuses() ),
				'meta_key'   => $key, // phpcs:ignore WordPress.DB.SlowDBQuery.slow_db_query_meta_key
				'meta_value' => $value, // phpcs:ignore WordPress.DB.SlowDBQuery.slow_db_query_meta_value
			)
		);
		return $ids ? (int) $ids[0] : 0;
	}

	/**
	 * Does something to an order while nobody else does: the buyer's return and our message often arrive together.
	 *
	 * @param int      $id   Order.
	 * @param callable $work Gets the order, read afresh.
	 * @return mixed
	 * @throws JWallet_Error When it is busy for too long.
	 */
	public static function alone( $id, callable $work ) {
		global $wpdb;
		$lock = 'jwallet_' . get_current_blog_id() . '_' . $id;
		// phpcs:ignore WordPress.DB.DirectDatabaseQuery
		if ( '1' !== (string) $wpdb->get_var( $wpdb->prepare( 'SELECT GET_LOCK(%s, 25)', $lock ) ) ) {
			throw new JWallet_Error( 'The order is busy.' );
		}
		try {
			clean_post_cache( $id );
			WC_Cache_Helper::invalidate_cache_group( 'orders' );
			$order = wc_get_order( $id );
			if ( ! $order instanceof WC_Order ) {
				throw new JWallet_Error( 'The order is gone.', 404 );
			}
			$order->read_meta_data( true );
			return $work( $order );
		} finally {
			$wpdb->query( $wpdb->prepare( 'SELECT RELEASE_LOCK(%s)', $lock ) ); // phpcs:ignore WordPress.DB.DirectDatabaseQuery
		}
	}
}
