<?php
/**
 * The plugin inside a real WordPress and WooCommerce, with a pretend jwallet that answers the way the real one does.
 *
 *   test/shop.sh up && test/shop.sh wp eval-file /test/plugin_test.php
 */

/** Keeps orders and refunds in memory, honours idempotency keys, and can be told to misbehave. */
class Pretend_JWallet {
	public $orders    = array();
	public $refunds   = array();
	public $endpoints = array();
	public $calls     = array();
	public $said      = array();
	public $livemode  = false;
	public $next      = array(); // What to do with the next calls: 'lost' does it and loses the answer, 'down' does nothing.

	public function answer( $_, $args, $url ) {
		if ( 0 !== strpos( $url, 'http://localhost:3001/' ) ) {
			return new WP_Error( 'offline', 'tests stay at home' );
		}
		$path          = substr( $url, strlen( 'http://localhost:3001' ) );
		$this->calls[] = $args['method'] . ' ' . $path;
		$trick         = array_shift( $this->next );
		if ( 'down' === $trick ) {
			return new WP_Error( 'http_request_failed', 'timed out' );
		}
		if ( ! preg_match( '/^Bearer sk_(test|live)_good/', $args['headers']['Authorization'] ) ) {
			return $this->reply( 401, array( 'error' => array( 'code' => 'api_key_invalid', 'message' => 'The API key is not valid.' ) ) );
		}
		$live = false !== strpos( $args['headers']['Authorization'], 'live' );
		$body = $args['body'] ? json_decode( $args['body'], true ) : array();
		$key  = isset( $args['headers']['Idempotency-Key'] ) ? $args['headers']['Idempotency-Key'] : '';
		if ( $key && isset( $this->said[ $key ] ) ) {
			list( $sent, $reply ) = $this->said[ $key ];
			$reply                = $sent === $body ? $reply : $this->reply( 400, array( 'error' => array( 'code' => 'idempotency_key_reused', 'message' => 'The key was used with different parameters.' ) ) );
		} else {
			$reply = $this->act( $args['method'], $path, $body, $live );
			if ( $key ) {
				$this->said[ $key ] = array( $body, $reply );
			}
		}
		return 'lost' === $trick ? new WP_Error( 'http_request_failed', 'timed out' ) : $reply;
	}

	private function act( $method, $path, $body, $live ) {
		if ( '/v1/account' === $path ) {
			return $this->reply( 200, array( 'id' => $live ? 'acct-live' : 'acct-test', 'livemode' => $live, 'charges_enabled' => true ) );
		}
		if ( 'POST /v1/webhook_endpoints' === "$method $path" ) {
			$id                     = 'we-' . count( $this->endpoints );
			$this->endpoints[ $id ] = array( 'id' => $id, 'status' => 'enabled' ) + $body;
			return $this->reply( 200, $this->endpoints[ $id ] + array( 'secret' => "whsec_$id" ) );
		}
		if ( preg_match( '#^/v1/webhook_endpoints/([\w-]+)(/disable)?$#', $path, $found ) ) {
			if ( isset( $found[2] ) ) {
				$this->endpoints[ $found[1] ]['status'] = 'disabled';
			}
			return isset( $this->endpoints[ $found[1] ] ) ? $this->reply( 200, $this->endpoints[ $found[1] ] ) : $this->missing();
		}
		if ( 'POST /v1/orders' === "$method $path" ) {
			$id                  = wp_generate_uuid4();
			$this->orders[ $id ] = array( 'id' => $id, 'status' => 'created', 'payment' => null, 'amount_refunded' => 0, 'checkout_url' => "http://localhost:3000/checkout/$id" ) + $body;
			return $this->reply( 200, $this->orders[ $id ] );
		}
		if ( preg_match( '#^/v1/orders/([\w-]+)$#', $path, $found ) ) {
			return isset( $this->orders[ $found[1] ] ) ? $this->reply( 200, $this->orders[ $found[1] ] ) : $this->missing();
		}
		if ( preg_match( '#^/v1/orders/([\w-]+)/refunds$#', $path, $found ) ) {
			$order = &$this->orders[ $found[1] ];
			if ( $body['amount'] > $order['amount'] - $order['amount_refunded'] ) {
				return $this->reply( 400, array( 'error' => array( 'code' => 'refund_too_large', 'message' => 'More than is left to refund.' ) ) );
			}
			$order['amount_refunded'] += $body['amount'];
			$this->refunds[]           = $body + array( 'id' => wp_generate_uuid4(), 'order' => $order['id'], 'status' => 'pending' );
			return $this->reply( 200, end( $this->refunds ) );
		}
		return $this->missing();
	}

	private function missing() {
		return $this->reply( 404, array( 'error' => array( 'code' => 'resource_missing', 'message' => 'No such thing.' ) ) );
	}

	private function reply( $status, $body ) {
		return array( 'headers' => array(), 'body' => wp_json_encode( $body ), 'response' => array( 'code' => $status, 'message' => '' ), 'cookies' => array() );
	}

	/** The buyer pays, and jwallet writes its message. */
	public function pay( $id ) {
		$this->orders[ $id ]['status']  = 'completed';
		$this->orders[ $id ]['payment'] = wp_generate_uuid4();
		return $this->event( 'order.completed', array( 'order' => array( 'id' => $id ), 'payment_id' => $this->orders[ $id ]['payment'] ) );
	}

	public function event( $type, $data, $extra = array() ) {
		return wp_json_encode( $extra + array( 'id' => wp_generate_uuid4(), 'object' => 'event', 'type' => $type, 'livemode' => false, 'data' => $data ) );
	}
}

$jwallet = new Pretend_JWallet();
add_filter( 'pre_http_request', array( $jwallet, 'answer' ), 10, 3 );
$mail = array();
add_filter(
	'pre_wp_mail',
	static function ( $_, $message ) use ( &$mail ) {
		$mail[] = $message['subject'];
		return true;
	},
	10,
	2
);

$checks   = 0;
$failures = array();
$is       = static function ( $what, $wanted, $got ) use ( &$checks, &$failures, &$section ) {
	++$checks;
	if ( $wanted !== $got ) {
		$failures[] = "$section: $what\n    wanted " . wp_json_encode( $wanted ) . "\n    got    " . wp_json_encode( $got );
	}
};
$scene    = static function ( $name ) use ( &$section ) {
	$section = $name;
};
$gateway  = static function () {
	return new JWallet_Gateway();
};
$save     = static function ( array $fields ) use ( $gateway ) {
	$_POST = array( 'woocommerce_jwallet_enabled' => '1' );
	foreach ( $fields + array( 'mode' => 'test', 'test_key' => '', 'live_key' => '', 'style' => 'popup', 'title' => 'Card or jwallet', 'description' => 'Pay by card.', 'api_url' => 'http://localhost:3001' ) as $name => $value ) {
		$_POST[ "woocommerce_jwallet_$name" ] = $value;
	}
	$used = $gateway();
	$used->process_admin_options();
	$_POST = array();
	return $used->get_errors();
};
$sell     = static function ( $total = '48.00' ) {
	$order = wc_create_order();
	$order->add_product( wc_get_products( array( 'limit' => 1 ) )[0], 1, array( 'subtotal' => $total, 'total' => $total ) );
	$order->set_payment_method( 'jwallet' );
	$order->set_created_via( 'checkout' );
	$order->set_billing_email( 'buyer@example.com' );
	$order->calculate_totals();
	$order->save();
	return $order->get_id();
};
$hear     = static function ( $body, $secret = null, $time = null ) {
	$secret = null === $secret ? JWallet_Account::connection( 'test' )['secret'] : $secret;
	$time   = null === $time ? time() : $time;
	return JWallet_Webhook::answer( $body, "t=$time,v1=" . hash_hmac( 'sha256', "$time.$body", $secret ) )[0];
};
$order    = static function ( $id ) {
	return wc_get_order( $id );
};
$notes    = static function ( $id ) {
	return implode( "\n", wp_list_pluck( wc_get_order_notes( array( 'order_id' => $id ) ), 'content' ) );
};
$paid     = static function ( $total = '48.00' ) use ( $sell, $gateway, $jwallet, $hear, $order ) {
	$id = $sell( $total );
	$gateway()->process_payment( $id );
	$hear( $jwallet->pay( $order( $id )->get_meta( '_jwallet_order' ) ) );
	return $id;
};
$about    = static function ( $id, $extra = array() ) use ( $order, $jwallet ) {
	$it = $jwallet->orders[ $order( $id )->get_meta( '_jwallet_order' ) ];
	return $extra + array( 'order_id' => $it['id'], 'payment_id' => $it['payment'], 'amount_minor' => $it['amount'], 'currency' => 'USD' );
};

delete_option( 'woocommerce_jwallet_settings' );
delete_option( 'jwallet_connection_test' );
delete_option( 'jwallet_connection_live' );
wp_set_current_user( 0 );

$scene( 'keys' );
$is( 'a key for the other mode is refused', 1, count( $save( array( 'test_key' => 'sk_live_good1' ) ) ) );
$is( 'and not kept', '', JWallet_Account::key( 'test' ) );
$is( 'an address without https is refused', 1, count( $save( array( 'api_url' => 'http://jwallet.example' ) ) ) );
$save( array( 'test_key' => 'sk_test_wrong' ) );
$is( 'a wrong key says so', 'Not connected: The API key is not valid.', $gateway()->connection_text( 'test' ) );
$save( array( 'test_key' => 'sk_test_good1234' ) );
$is( 'a good key connects', 'whsec_we-0', JWallet_Account::connection( 'test' )['secret'] );
$is( 'jwallet will write to this shop', JWallet_Account::webhook_url(), $jwallet->endpoints['we-0']['url'] );
$save( array( 'title' => 'Card' ) );
$is( 'saving again keeps the key', 'sk_test_good1234', JWallet_Account::key( 'test' ) );
$is( 'and the one endpoint', 1, count( $jwallet->endpoints ) );
$page = $gateway()->generate_settings_html( array(), false );
$is( 'the page never holds the key', false, strpos( $page, 'sk_test_good1234' ) );
$is( 'only its ends', true, false !== strpos( $page, 'sk_test_...1234' ) );

$scene( 'who sees it' );
$is( 'visitors do not, in test mode', false, $gateway()->is_available() );
wp_set_current_user( 1 );
$is( 'staff do', true, $gateway()->is_available() );
$is( 'and are told', true, false !== strpos( $gateway()->get_description(), 'nobody is charged' ) );
wp_set_current_user( 0 );
$settings = get_option( 'woocommerce_jwallet_settings' );
update_option( 'woocommerce_jwallet_settings', array( 'test_public' => 'yes' ) + $settings );
$is( 'everyone does when asked', true, $gateway()->is_available() );
update_option( 'woocommerce_currency', 'EUR' );
$is( 'not in a currency we do not take', false, $gateway()->is_available() );
update_option( 'woocommerce_currency', 'USD' );

$scene( 'cents' );
foreach ( array( '19.99' => 1999, '0.07' => 7, '1.10' => 110, '1.15' => 115, '4.35' => 435, '1234567.89' => 123456789 ) as $amount => $cents ) {
	$is( "$amount", $cents, JWallet_Payments::minor( $amount, 'USD' ) );
	$is( "$amount and back", (string) $amount, JWallet_Payments::major( $cents, 'USD' ) );
}

$scene( 'paying' );
$id     = $sell( '19.99' );
$result = $gateway()->process_payment( $id );
$first  = $order( $id )->get_meta( '_jwallet_order' );
$is( 'the buyer goes to our page', $order( $id )->get_checkout_payment_url( true ), $result['redirect'] );
$is( 'for the right amount', 1999, $jwallet->orders[ $first ]['amount'] );
$gateway()->process_payment( $id );
$is( 'pressing twice makes one order', $first, $order( $id )->get_meta( '_jwallet_order' ) );
$body = $jwallet->pay( $first );
$is( 'a forged message is refused', 400, $hear( $body, 'whsec_guess' ) );
$is( 'an old one too', 400, $hear( $body, null, time() - 301 ) );
$is( 'and one without a signature', 400, JWallet_Webhook::answer( $body, '' )[0] );
$is( 'so nothing changed', 'pending', $order( $id )->get_status() );
$is( 'the real one is accepted', 200, $hear( $body ) );
$is( 'and the order is paid', array( 'processing', $jwallet->orders[ $first ]['payment'] ), array( $order( $id )->get_status(), $order( $id )->get_transaction_id() ) );
$count = count( $mail );
$hear( $body );
JWallet_Payments::settle( $id );
$is( 'hearing it again changes nothing', $count, count( $mail ) );
$is( 'the order says it was a test', true, false !== strpos( $notes( $id ), 'test mode' ) );
$is( 'a message about somebody else\'s order is fine', 200, $hear( $jwallet->event( 'order.completed', array( 'order' => array( 'id' => 'other' ) ) ) ) );
$calls = count( $jwallet->calls );
$is( 'so is a test event', 200, $hear( $jwallet->event( 'order.completed', array( 'order' => array( 'id' => $first ) ), array( 'test_event' => true ) ) ) );
$is( 'which touches nothing', $calls, count( $jwallet->calls ) );

$scene( 'a message that lies' );
$id = $sell();
$gateway()->process_payment( $id );
$hear( $jwallet->event( 'order.completed', array( 'order' => array( 'id' => $order( $id )->get_meta( '_jwallet_order' ) ), 'payment_id' => 'x' ) ) );
$is( 'we ask jwallet, who says no', 'pending', $order( $id )->get_status() );

$scene( 'a cart that changes while it is being paid' );
$id = $sell( '10.00' );
$gateway()->process_payment( $id );
$old = $order( $id )->get_meta( '_jwallet_order' );
$it  = $order( $id );
$it->set_total( '25.00' );
$it->save();
$gateway()->process_payment( $id );
$new = $order( $id )->get_meta( '_jwallet_order' );
$is( 'a new amount is a new order', 2500, $jwallet->orders[ $new ]['amount'] );
$hear( $jwallet->pay( $old ) );
$is( 'paying the old one is not enough', 'on-hold', $order( $id )->get_status() );
$is( 'and staff are told', true, false !== strpos( $notes( $id ), '10.00 USD, which is not' ) );

$scene( 'a discount code used at the checkout' );
$id = $sell( '48.00' );
$gateway()->process_payment( $id );
$old                              = $order( $id )->get_meta( '_jwallet_order' );
$jwallet->orders[ $old ]['amount']   = 4320;
$jwallet->orders[ $old ]['discount'] = array( 'code' => 'HELLO10', 'amount' => 480 );
$gateway()->process_payment( $id );
$is( 'coming back to pay keeps the code', $old, $order( $id )->get_meta( '_jwallet_order' ) );
$body = $jwallet->pay( $old );
$hear( $body );
$hear( $body );
$is( 'is paid, for what was paid', array( 'processing', '43.20' ), array( $order( $id )->get_status(), $order( $id )->get_total() ) );
$is( 'with the code on the order, once', array( 'Code HELLO10 -4.80' ), array_values( array_map( static function ( $line ) {
	return $line->get_name() . ' ' . wc_format_decimal( $line->get_total(), 2 );
}, $order( $id )->get_fees() ) ) );
$it = $order( $id );
wc_create_refund( array( 'order_id' => $id, 'amount' => $it->get_total(), 'refund_payment' => true ) );
$is( 'and all of it can go back', array( 'refunded', 4320 ), array( $order( $id )->get_status(), end( $jwallet->refunds )['amount'] ) );
$id = $sell( '48.00' );
$gateway()->process_payment( $id );
$old                              = $order( $id )->get_meta( '_jwallet_order' );
$jwallet->orders[ $old ]['amount']   = 4000;
$jwallet->orders[ $old ]['discount'] = array( 'code' => 'HELLO10', 'amount' => 480 );
$hear( $jwallet->pay( $old ) );
$is( 'one that does not explain the difference holds the order', array( 'on-hold', '48.00' ), array( $order( $id )->get_status(), $order( $id )->get_total() ) );

$scene( 'paid twice' );
$id = $sell( '10.00' );
$gateway()->process_payment( $id );
$old = $order( $id )->get_meta( '_jwallet_order' );
$it  = $order( $id );
$it->set_total( '25.00' );
$it->save();
$gateway()->process_payment( $id );
$hear( $jwallet->pay( $order( $id )->get_meta( '_jwallet_order' ) ) );
$hear( $jwallet->pay( $old ) );
$is( 'the order stays paid', 'processing', $order( $id )->get_status() );
$is( 'and staff are told', true, false !== strpos( $notes( $id ), 'paid twice' ) );

$scene( 'when jwallet does not answer' );
$id            = $sell();
$jwallet->next = array( 'down', 'down' );
$is( 'the buyer can try again', 'failure', $gateway()->process_payment( $id )['result'] );
$made          = count( $jwallet->orders );
$jwallet->next = array( 'lost', 'lost' );
$gateway()->process_payment( $id );
$gateway()->process_payment( $id );
$is( 'and lost answers never make a second order', $made + 1, count( $jwallet->orders ) );
$body          = $jwallet->pay( $order( $id )->get_meta( '_jwallet_order' ) );
$jwallet->next = array( 'down', 'down' );
$is( 'a message we cannot check comes again', 500, $hear( $body ) );
$is( 'and then counts', array( 200, 'processing' ), array( $hear( $body ), $order( $id )->get_status() ) );

$scene( 'unpaid orders' );
$id = $sell();
$gateway()->process_payment( $id );
$is( 'one that was never paid is let go', true, apply_filters( 'woocommerce_cancel_unpaid_order', true, $order( $id ) ) );
$jwallet->pay( $order( $id )->get_meta( '_jwallet_order' ) );
$is( 'one whose message got lost is kept', false, apply_filters( 'woocommerce_cancel_unpaid_order', true, $order( $id ) ) );
$is( 'and paid', 'processing', $order( $id )->get_status() );

$scene( 'refunds from here' );
$refund = static function ( $id, $amount, $reason = '' ) {
	return wc_create_refund( array( 'order_id' => $id, 'amount' => $amount, 'reason' => $reason, 'refund_payment' => true ) );
};
$id     = $paid();
$made   = $refund( $id, '8.00', 'A loose thread' );
$is( 'goes through', false, is_wp_error( $made ) );
$is( 'for the right amount and reason', array( 800, 'A loose thread' ), array( end( $jwallet->refunds )['amount'], end( $jwallet->refunds )['reason'] ) );
$hear( $jwallet->event( 'refund.succeeded', array( 'amount_minor' => 800 ) + $about( $id ) ) );
$is( 'and is written down once', array( 1, '8.00' ), array( count( $order( $id )->get_refunds() ), wc_format_decimal( $order( $id )->get_total_refunded(), 2 ) ) );
$refund( $id, '8.00' );
$is( 'the same amount again is another refund', 1600, $jwallet->orders[ $order( $id )->get_meta( '_jwallet_order' ) ]['amount_refunded'] );
$jwallet->next = array( 'lost', 'lost' );
$is( 'a lost answer says so', true, is_wp_error( $refund( $id, '5.00', 'Late' ) ) );
$is( 'pressing Refund again works', false, is_wp_error( $refund( $id, '5.00', 'Late, sorry' ) ) );
$is( 'and gives it back once', 2100, $jwallet->orders[ $order( $id )->get_meta( '_jwallet_order' ) ]['amount_refunded'] );
$refund( $id, '27.00' );
$is( 'all of it', 'refunded', $order( $id )->get_status() );

$scene( 'refunds from the dashboard' );
$id = $paid();
$jwallet->orders[ $order( $id )->get_meta( '_jwallet_order' ) ]['amount_refunded'] = 1200;
$body = $jwallet->event( 'refund.succeeded', array( 'amount_minor' => 1200 ) + $about( $id ) );
$hear( $body );
$hear( $body );
$hear( $jwallet->event( 'refund.succeeded', array( 'amount_minor' => 1200 ) + $about( $id ) ) );
$is( 'show up here, once', array( 1, '12.00' ), array( count( $order( $id )->get_refunds() ), wc_format_decimal( $order( $id )->get_total_refunded(), 2 ) ) );
$hear( $jwallet->event( 'refund.failed', array( 'amount_minor' => 1200 ) + $about( $id ) ) );
$is( 'one that bounces holds the order', 'on-hold', $order( $id )->get_status() );

$scene( 'disputes' );
$id    = $paid();
$count = count( $mail );
$news  = array( 'dispute_id' => 'dp-1', 'evidence_due_by' => '2027-01-08T23:59:59Z' );
$hear( $jwallet->event( 'dispute.created', array( 'status' => 'NEEDS_RESPONSE' ) + $news + $about( $id ) ) );
$is( 'hold the order', 'on-hold', $order( $id )->get_status() );
$is( 'and say until when', true, false !== strpos( $notes( $id ), 'January 8, 2027' ) );
$hear( $jwallet->event( 'dispute.closed', array( 'status' => 'WON' ) + $news + $about( $id ) ) );
$is( 'won, it goes on', 'processing', $order( $id )->get_status() );
$is( 'without telling the buyer anything new', $count, count( $mail ) );
$hear( $jwallet->event( 'dispute.updated', array( 'status' => 'UNDER_REVIEW' ) + $news + $about( $id ) ) );
$is( 'late news does not hold it again', 'processing', $order( $id )->get_status() );
$id    = $paid();
$count = count( $mail );
$hear( $jwallet->event( 'dispute.created', array( 'status' => 'NEEDS_RESPONSE' ) + $news + $about( $id ) ) );
$hear( $jwallet->event( 'dispute.closed', array( 'status' => 'LOST' ) + $news + $about( $id ) ) );
$is( 'lost, the money is gone', array( 'refunded', '48.00' ), array( $order( $id )->get_status(), wc_format_decimal( $order( $id )->get_total_refunded(), 2 ) ) );
$is( 'and the buyer gets no odd mail', $count, count( $mail ) );

$scene( 'going live' );
$tested = $paid();
$save( array( 'mode' => 'live', 'live_key' => 'sk_live_good9' ) );
$is( 'everyone sees it', true, $gateway()->is_available() );
$is( 'without the test text', false, strpos( $gateway()->get_description(), '4242' ) );
$is( 'an order made in test is refunded in test', false, is_wp_error( $refund( $tested, '1.00' ) ) );
$save( array( 'mode' => 'live', 'test_key_forget' => '1' ) );
$is( 'taking a key out stops its messages', array( '', 'disabled' ), array( JWallet_Account::key( 'test' ), $jwallet->endpoints['we-0']['status'] ) );

delete_option( 'woocommerce_jwallet_settings' );
delete_option( 'jwallet_connection_test' );
delete_option( 'jwallet_connection_live' );
echo $failures ? implode( "\n", $failures ) . "\n" : '';
printf( "%d checks, %d failed\n", $checks, count( $failures ) );
exit( $failures ? 1 : 0 );
