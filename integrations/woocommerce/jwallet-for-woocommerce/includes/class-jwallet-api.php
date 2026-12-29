<?php
/**
 * Talking to jwallet.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

/** The few calls a shop needs, with one key. */
class JWallet_Api {
	const TIMEOUT = 20;

	/**
	 * The shop's secret key.
	 *
	 * @var string
	 */
	private $key;

	/**
	 * Where jwallet answers.
	 *
	 * @var string
	 */
	private $base;

	/**
	 * A client for one key.
	 *
	 * @param string $key  sk_test_... or sk_live_...
	 * @param string $base Where jwallet answers.
	 */
	public function __construct( $key, $base ) {
		$this->key  = $key;
		$this->base = untrailingslashit( $base );
	}

	/**
	 * Reads something.
	 *
	 * @param string $path Such as /v1/account.
	 * @return array
	 * @throws JWallet_Error When it cannot be read.
	 */
	public function get( $path ) {
		return $this->request( 'GET', $path );
	}

	/**
	 * Changes something. The same key twice does it once.
	 *
	 * @param string $path            Such as /v1/orders.
	 * @param array  $body            What to send.
	 * @param string $idempotency_key Unique to this change.
	 * @return array
	 * @throws JWallet_Error When it was refused, or nobody knows.
	 */
	public function post( $path, array $body, $idempotency_key ) {
		return $this->request( 'POST', $path, $body, $idempotency_key );
	}

	/**
	 * One request, asked a second time when the first got no clear answer.
	 *
	 * @param string $method          GET or POST.
	 * @param string $path            Path.
	 * @param array  $body            What to send.
	 * @param string $idempotency_key Unique to this change.
	 * @return array
	 * @throws JWallet_Error When it failed.
	 */
	private function request( $method, $path, ?array $body = null, $idempotency_key = '' ) {
		try {
			return $this->attempt( $method, $path, $body, $idempotency_key );
		} catch ( JWallet_Error $error ) {
			if ( ! $error->is_unknown() ) {
				throw $error;
			}
			return $this->attempt( $method, $path, $body, $idempotency_key );
		}
	}

	/**
	 * One try.
	 *
	 * @param string     $method          GET or POST.
	 * @param string     $path            Path.
	 * @param array|null $body            What to send.
	 * @param string     $idempotency_key Unique to this change.
	 * @return array
	 * @throws JWallet_Error When it failed.
	 */
	private function attempt( $method, $path, $body, $idempotency_key ) {
		$headers = array(
			'Authorization' => 'Bearer ' . $this->key,
			'Accept'        => 'application/json',
			'User-Agent'    => 'jwallet-for-woocommerce/' . JWALLET_WC_VERSION,
		);
		if ( null !== $body ) {
			$headers['Content-Type']    = 'application/json';
			$headers['Idempotency-Key'] = $idempotency_key;
		}
		$response = wp_remote_request(
			$this->base . $path,
			array(
				'method'      => $method,
				'headers'     => $headers,
				'body'        => null === $body ? null : wp_json_encode( $body ),
				'timeout'     => self::TIMEOUT,
				'redirection' => 0,
			)
		);
		if ( is_wp_error( $response ) ) {
			throw new JWallet_Error( __( 'jwallet did not answer. Please try again.', 'jwallet-for-woocommerce' ) );
		}
		$status = (int) wp_remote_retrieve_response_code( $response );
		$answer = json_decode( wp_remote_retrieve_body( $response ), true );
		if ( $status >= 200 && $status < 300 && is_array( $answer ) ) {
			return $answer;
		}
		$error   = is_array( $answer ) && isset( $answer['error'] ) && is_array( $answer['error'] ) ? $answer['error'] : array();
		$message = isset( $error['message'] ) ? (string) $error['message'] : __( 'jwallet gave an answer we could not read.', 'jwallet-for-woocommerce' );
		// A page that is not ours, at the right address or the wrong one, tells us nothing about the money.
		throw new JWallet_Error( $message, $status >= 200 && $status < 400 ? 0 : $status, isset( $error['code'] ) ? $error['code'] : '' );
	}
}
