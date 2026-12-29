<?php
/**
 * When a buyer's bank questions a payment.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

/** Holds the order while a dispute is open and records how it ends. */
class JWallet_Disputes {
	const BEFORE = '_jwallet_before_dispute';
	const ENDED  = '_jwallet_dispute_ended';
	const QUIET  = array( 'customer_processing_order', 'customer_completed_order', 'customer_refunded_order', 'customer_partially_refunded_order', 'new_order' );

	/**
	 * A dispute was opened, or moved on.
	 *
	 * @param WC_Order $order Order.
	 * @param array    $data  The message.
	 */
	public static function open( $order, array $data ) {
		// News of an ended dispute can overtake news of its start.
		if ( $order->get_meta( self::BEFORE ) || $order->get_meta( self::ENDED ) === $data['dispute_id'] ) {
			return;
		}
		$order->update_meta_data( self::BEFORE, $order->get_status() );
		$due = empty( $data['evidence_due_by'] ) ? '' : wp_date( get_option( 'date_format' ), strtotime( $data['evidence_due_by'] ) );
		$order->update_status(
			'on-hold',
			$due
				/* translators: %s: date */
				? sprintf( __( 'The buyer\'s bank disputes this payment. Answer in the jwallet dashboard by %s. Do not ship until it is settled.', 'jwallet-for-woocommerce' ), $due )
				: __( 'The buyer\'s bank disputes this payment. Answer in the jwallet dashboard. Do not ship until it is settled.', 'jwallet-for-woocommerce' )
		);
	}

	/**
	 * A dispute ended.
	 *
	 * @param WC_Order $order Order.
	 * @param array    $data  The message.
	 */
	public static function close( $order, array $data ) {
		$before = $order->get_meta( self::BEFORE );
		$order->delete_meta_data( self::BEFORE );
		$order->update_meta_data( self::ENDED, $data['dispute_id'] );
		$lost = 'LOST' === strtoupper( (string) $data['status'] );
		self::quietly(
			static function () use ( $order, $data, $before, $lost ) {
				$note = $lost
					? __( 'The dispute was lost. The buyer\'s bank has taken the money back.', 'jwallet-for-woocommerce' )
					: __( 'The dispute is over and the money stays with you.', 'jwallet-for-woocommerce' );
				// Staff may have moved the order on themselves in the meantime.
				if ( $before && $order->has_status( 'on-hold' ) ) {
					$order->update_status( $before, $note );
				} else {
					$order->add_order_note( $note );
					$order->save();
				}
				if ( $lost ) {
					JWallet_Refunds::write_down( $order, (int) $data['amount_minor'], __( 'Lost dispute', 'jwallet-for-woocommerce' ) );
				}
			}
		);
	}

	/**
	 * Without mail to the buyer: "we are preparing your order" is not what they expect to read here.
	 *
	 * @param callable $work What to do.
	 */
	private static function quietly( callable $work ) {
		foreach ( self::QUIET as $email ) {
			add_filter( 'woocommerce_email_enabled_' . $email, '__return_false', 99 );
		}
		try {
			$work();
		} finally {
			foreach ( self::QUIET as $email ) {
				remove_filter( 'woocommerce_email_enabled_' . $email, '__return_false', 99 );
			}
		}
	}
}
