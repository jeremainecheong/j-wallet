<?php
/**
 * The shop's two sets of keys, and what each is connected to.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

/** Test and live are two accounts. An order stays with the one it was paid in. */
class JWallet_Account {
	const SETTINGS = 'woocommerce_jwallet_settings';
	const EVENTS   = array( 'order.completed', 'refund.requested', 'refund.succeeded', 'refund.failed', 'dispute.created', 'dispute.updated', 'dispute.closed' );

	/** The settings as saved. */
	public static function settings() {
		return (array) get_option( self::SETTINGS, array() );
	}

	/** Which of the two new orders go to. */
	public static function mode() {
		$settings = self::settings();
		return isset( $settings['mode'] ) && 'live' === $settings['mode'] ? 'live' : 'test';
	}

	/**
	 * A mode's secret key, or nothing.
	 *
	 * @param string $mode test or live.
	 */
	public static function key( $mode ) {
		$settings = self::settings();
		return isset( $settings[ $mode . '_key' ] ) ? (string) $settings[ $mode . '_key' ] : '';
	}

	/** Where jwallet answers. A constant in wp-config.php wins over the setting. */
	public static function base() {
		if ( defined( 'JWALLET_API_URL' ) ) {
			return JWALLET_API_URL;
		}
		$settings = self::settings();
		return empty( $settings['api_url'] ) ? 'http://localhost:3001' : $settings['api_url'];
	}

	/**
	 * A client for one mode.
	 *
	 * @param string $mode test or live.
	 * @return JWallet_Api
	 * @throws JWallet_Error Without a key.
	 */
	public static function api( $mode ) {
		$key = self::key( $mode );
		if ( '' === $key ) {
			/* translators: %s: test or live */
			throw new JWallet_Error( sprintf( __( 'jwallet has no %s key.', 'jwallet-for-woocommerce' ), $mode ), 401 );
		}
		return new JWallet_Api( $key, self::base() );
	}

	/** Where jwallet tells this shop about payments. */
	public static function webhook_url() {
		return WC()->api_request_url( 'jwallet' );
	}

	/**
	 * What we know about a mode's connection: endpoint, secret, url, seen, problem.
	 *
	 * @param string $mode test or live.
	 */
	public static function connection( $mode ) {
		return (array) get_option( 'jwallet_connection_' . $mode, array() );
	}

	/**
	 * Remembers something about a connection.
	 *
	 * @param string $mode  test or live.
	 * @param array  $facts What to add or replace.
	 */
	public static function remember( $mode, array $facts ) {
		update_option( 'jwallet_connection_' . $mode, array_merge( self::connection( $mode ), $facts ), false );
	}

	/**
	 * Checks a key and asks jwallet to send this shop its messages. Safe to repeat.
	 *
	 * @param string $mode test or live.
	 * @throws JWallet_Error When the key is not one for this mode.
	 */
	public static function connect( $mode ) {
		$api     = self::api( $mode );
		$account = $api->get( '/v1/account' );
		if ( empty( $account['livemode'] ) !== ( 'test' === $mode ) ) {
			throw new JWallet_Error( __( 'That key belongs to the other mode.', 'jwallet-for-woocommerce' ), 400 );
		}
		$known = self::connection( $mode );
		$facts = array(
			'account'         => $account['id'],
			'charges_enabled' => ! empty( $account['charges_enabled'] ),
			'problem'         => '',
		);
		$same  = isset( $known['url'], $known['account'], $known['secret'] ) && self::webhook_url() === $known['url'] && $account['id'] === $known['account'];
		if ( ! $same || ! self::still_listening( $api, $known['endpoint'] ) ) {
			$facts += self::listen( $api );
		}
		self::remember( $mode, $facts );
	}

	/**
	 * Whether the shop's endpoint at jwallet is there and on.
	 *
	 * @param JWallet_Api $api      Client.
	 * @param string      $endpoint Its id.
	 */
	private static function still_listening( $api, $endpoint ) {
		try {
			$found = $api->get( '/v1/webhook_endpoints/' . rawurlencode( $endpoint ) );
			return isset( $found['status'] ) && 'enabled' === strtolower( $found['status'] );
		} catch ( JWallet_Error $error ) {
			// Only a clear "no such endpoint" is a reason to make another.
			return 404 !== $error->status;
		}
	}

	/**
	 * Makes the endpoint. A shop jwallet cannot reach, such as one on a laptop, still works: we ask instead of being told.
	 *
	 * @param JWallet_Api $api Client.
	 */
	private static function listen( $api ) {
		$url = self::webhook_url();
		try {
			$made = $api->post(
				'/v1/webhook_endpoints',
				array(
					'url'            => $url,
					'enabled_events' => self::EVENTS,
				),
				wp_generate_uuid4()
			);
			return array(
				'endpoint' => $made['id'],
				'secret'   => $made['secret'],
				'url'      => $url,
				'seen'     => 0,
			);
		} catch ( JWallet_Error $error ) {
			return array(
				'endpoint' => '',
				'secret'   => '',
				'url'      => '',
				'seen'     => 0,
				'unheard'  => $error->getMessage(),
			);
		}
	}

	/**
	 * Stops the messages and forgets the connection, before a key is taken out or replaced.
	 *
	 * @param string $mode test or live.
	 */
	public static function disconnect( $mode ) {
		$known = self::connection( $mode );
		if ( ! empty( $known['endpoint'] ) ) {
			try {
				self::api( $mode )->post( '/v1/webhook_endpoints/' . rawurlencode( $known['endpoint'] ) . '/disable', array(), wp_generate_uuid4() );
			} catch ( JWallet_Error $error ) {
				// The key may already be revoked. Messages we no longer have the secret for are refused.
				unset( $error );
			}
		}
		delete_option( 'jwallet_connection_' . $mode );
	}

	/**
	 * Writes to WooCommerce, Status, Logs.
	 *
	 * @param string $message What happened. Never a key.
	 */
	public static function log( $message ) {
		wc_get_logger()->warning( $message, array( 'source' => 'jwallet' ) );
	}
}
