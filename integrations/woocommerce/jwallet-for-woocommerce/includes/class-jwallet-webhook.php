<?php
/**
 * Messages from jwallet.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

/** Believes nothing that is not signed, and acts on each message once. */
class JWallet_Webhook {
	const HANDLED = '_jwallet_events';

	const TOLERANCE = 300;

	/** POST /?wc-api=jwallet */
	public static function receive() {
		$body   = file_get_contents( 'php://input' );
		$header = isset( $_SERVER['HTTP_JWALLET_SIGNATURE'] ) ? sanitize_text_field( wp_unslash( $_SERVER['HTTP_JWALLET_SIGNATURE'] ) ) : '';
		list( $status, $said ) = self::answer( (string) $body, $header );
		status_header( $status );
		header( 'Content-Type: text/plain; charset=utf-8' );
		echo esc_html( $said );
		exit;
	}

	/**
	 * Deals with one message. Anything but 200 makes jwallet send it again later.
	 *
	 * @param string $body   As it arrived.
	 * @param string $header JWallet-Signature.
	 * @return array Status and what to say.
	 */
	public static function answer( $body, $header ) {
		$mode = self::signed_for( $body, $header, time() );
		if ( ! $mode ) {
			return array( 400, 'signature not valid' );
		}
		$event = json_decode( $body, true );
		if ( ! is_array( $event ) || empty( $event['id'] ) || empty( $event['type'] ) || ! isset( $event['data'] ) || ! is_array( $event['data'] ) ) {
			return array( 400, 'not an event' );
		}
		JWallet_Account::remember( $mode, array( 'seen' => time() ) );
		if ( ! empty( $event['test_event'] ) ) {
			return array( 200, 'test received' );
		}
		try {
			return array( 200, self::handle( $event, $mode ) );
		} catch ( JWallet_Error $error ) {
			JWallet_Account::log( "Message {$event['id']} ({$event['type']}): {$error->getMessage()}" );
			return array( 500, 'try again later' );
		}
	}

	/**
	 * Which mode's secret signed this, or nothing.
	 *
	 * @param string $body   As it arrived.
	 * @param string $header JWallet-Signature.
	 * @param int    $now    Unix time.
	 */
	public static function signed_for( $body, $header, $now ) {
		$time  = '';
		$given = array();
		foreach ( explode( ',', $header ) as $part ) {
			$pair = explode( '=', trim( $part ), 2 );
			if ( 't' === $pair[0] && isset( $pair[1] ) ) {
				$time = $pair[1];
			} elseif ( 'v1' === $pair[0] && isset( $pair[1] ) ) {
				$given[] = $pair[1];
			}
		}
		if ( ! ctype_digit( $time ) || abs( $now - (int) $time ) > self::TOLERANCE ) {
			return '';
		}
		foreach ( array( 'live', 'test' ) as $mode ) {
			$known = JWallet_Account::connection( $mode );
			if ( empty( $known['secret'] ) ) {
				continue;
			}
			$wanted = hash_hmac( 'sha256', $time . '.' . $body, $known['secret'] );
			foreach ( $given as $signature ) {
				if ( hash_equals( $wanted, $signature ) ) {
					return $mode;
				}
			}
		}
		return '';
	}

	/**
	 * Acts on a message.
	 *
	 * @param array  $event The message.
	 * @param string $mode  test or live.
	 * @return string
	 * @throws JWallet_Error When jwallet does not answer.
	 */
	private static function handle( array $event, $mode ) {
		$data = $event['data'];
		if ( 'order.completed' === $event['type'] ) {
			$paid = isset( $data['order']['id'] ) ? $data['order']['id'] : '';
			$id   = JWallet_Payments::find( $paid );
			if ( $id ) {
				JWallet_Payments::settle( $id, $paid, $mode );
			}
			return $id ? 'done' : 'not an order of this shop';
		}
		$dispute = 0 === strpos( $event['type'], 'dispute.' );
		$id      = $dispute ? JWallet_Payments::find_by_payment( isset( $data['payment_id'] ) ? $data['payment_id'] : '' ) : JWallet_Payments::find( isset( $data['order_id'] ) ? $data['order_id'] : '' );
		if ( ! $id ) {
			return 'not an order of this shop';
		}
		JWallet_Payments::alone(
			$id,
			static function ( $order ) use ( $event, $data ) {
				$handled = array_filter( (array) $order->get_meta( self::HANDLED ) );
				if ( in_array( $event['id'], $handled, true ) ) {
					return;
				}
				self::act( $event['type'], $order, $data );
				$handled[] = $event['id'];
				$order->update_meta_data( self::HANDLED, array_slice( $handled, -30 ) );
				$order->save();
			}
		);
		return 'done';
	}

	/**
	 * What each kind means for the order.
	 *
	 * @param string   $type  Kind.
	 * @param WC_Order $order Order.
	 * @param array    $data  The message.
	 * @throws JWallet_Error When jwallet does not answer.
	 */
	private static function act( $type, $order, array $data ) {
		// An order paid twice has a second payment, which staff sort out in jwallet. Only the first one is this order's money.
		$ours = isset( $data['payment_id'] ) && $data['payment_id'] === $order->get_transaction_id();
		if ( ! $ours ) {
			return;
		}
		switch ( $type ) {
			case 'refund.requested':
			case 'refund.succeeded':
				JWallet_Refunds::catch_up( $order );
				break;
			case 'refund.failed':
				JWallet_Refunds::bounced( $order, $data );
				break;
			case 'dispute.closed':
				JWallet_Disputes::close( $order, $data );
				break;
			case 'dispute.created':
			case 'dispute.updated':
				JWallet_Disputes::open( $order, $data );
				break;
		}
	}
}
