<?php
/**
 * Money back, started here or in the jwallet dashboard.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

/** Keeps both sides' idea of what was given back the same. */
class JWallet_Refunds {
	const ASKED = '_jwallet_refund_asked'; // A refund whose answer never came.
	const NTH   = '_jwallet_refund_count';

	/**
	 * Gives money back because staff pressed Refund here.
	 *
	 * @param WC_Order   $order  Order.
	 * @param float|null $amount How much. Null for all of it.
	 * @param string     $reason Why.
	 * @throws JWallet_Error When jwallet refuses, or nobody knows.
	 */
	public static function give( $order, $amount, $reason ) {
		$currency = $order->get_currency();
		$minor    = JWallet_Payments::minor( null === $amount ? $order->get_total() : $amount, $currency );
		$nth      = (int) $order->get_meta( self::NTH );
		$asked    = $order->get_meta( self::ASKED );
		// Pressing Refund again after a lost answer must not give the money back twice.
		if ( ! is_array( $asked ) || $asked['body']['amount'] !== $minor ) {
			$asked = array(
				'body' => array(
					'amount' => $minor,
					'reason' => mb_substr( (string) $reason, 0, 200 ),
				),
				'key'  => 'woo-refund-' . $order->get_meta( JWallet_Payments::ORDER ) . '-' . $nth . '-' . $minor,
			);
			$order->update_meta_data( self::ASKED, $asked );
			$order->save();
		}
		try {
			$refund = JWallet_Payments::api( $order )->post( '/v1/orders/' . rawurlencode( $order->get_meta( JWallet_Payments::ORDER ) ) . '/refunds', $asked['body'], $asked['key'] );
		} catch ( JWallet_Error $error ) {
			if ( ! $error->is_unknown() ) {
				self::answered( $order, $nth );
			}
			throw $error;
		}
		self::answered( $order, $nth );
		$money = JWallet_Payments::major( $minor, $currency ) . ' ' . $currency;
		$order->add_order_note(
			'succeeded' === $refund['status']
				/* translators: 1: amount, 2: refund */
				? sprintf( __( 'jwallet gave %1$s back. Refund %2$s.', 'jwallet-for-woocommerce' ), $money, $refund['id'] )
				/* translators: 1: amount, 2: refund */
				: sprintf( __( 'jwallet is sending %1$s back to the buyer\'s card. Refund %2$s.', 'jwallet-for-woocommerce' ), $money, $refund['id'] )
		);
	}

	/**
	 * We know how that one went, so the next is a new one.
	 *
	 * @param WC_Order $order Order.
	 * @param int      $nth   Which it was.
	 */
	private static function answered( $order, $nth ) {
		$order->delete_meta_data( self::ASKED );
		$order->update_meta_data( self::NTH, $nth + 1 );
		$order->save();
	}

	/**
	 * Writes down refunds made in the jwallet dashboard. WooCommerce saves its own before it asks us, so those already count.
	 *
	 * @param WC_Order $order Order.
	 * @throws JWallet_Error When jwallet does not answer.
	 */
	public static function catch_up( $order ) {
		$jwallet  = JWallet_Payments::api( $order )->get( '/v1/orders/' . rawurlencode( $order->get_meta( JWallet_Payments::ORDER ) ) );
		$currency = $order->get_currency();
		$missing  = (int) $jwallet['amount_refunded'] - JWallet_Payments::minor( $order->get_total_refunded(), $currency );
		if ( $missing > 0 ) {
			self::write_down( $order, $missing, __( 'Refunded in the jwallet dashboard', 'jwallet-for-woocommerce' ) );
		}
	}

	/**
	 * Records money that has already gone back.
	 *
	 * @param WC_Order $order  Order.
	 * @param int      $minor  Cents.
	 * @param string   $reason Shown on the order.
	 */
	public static function write_down( $order, $minor, $reason ) {
		$left = JWallet_Payments::minor( $order->get_remaining_refund_amount(), $order->get_currency() );
		if ( min( $minor, $left ) <= 0 ) {
			return;
		}
		$made = wc_create_refund(
			array(
				'order_id'       => $order->get_id(),
				'amount'         => JWallet_Payments::major( min( $minor, $left ), $order->get_currency() ),
				'reason'         => $reason,
				'refund_payment' => false,
				'restock_items'  => false,
			)
		);
		if ( is_wp_error( $made ) ) {
			JWallet_Account::log( "Order {$order->get_id()}: a refund could not be written down: {$made->get_error_message()}" );
		}
	}

	/**
	 * The bank sent a refund back.
	 *
	 * @param WC_Order $order Order.
	 * @param array    $data  The message.
	 */
	public static function bounced( $order, array $data ) {
		$currency = strtoupper( $data['currency'] );
		$money    = JWallet_Payments::major( (int) $data['amount_minor'], $currency ) . ' ' . $currency;
		$order->update_status(
			'on-hold',
			/* translators: %s: amount */
			sprintf( __( 'A refund of %s did not go through, so the buyer does not have the money. Delete that refund below, then refund again or pay the buyer another way.', 'jwallet-for-woocommerce' ), $money )
		);
	}
}
