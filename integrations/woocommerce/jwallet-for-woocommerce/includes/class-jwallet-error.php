<?php
/**
 * What went wrong when jwallet was asked for something.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

/** An answer that is not the one we wanted, or no answer at all. */
class JWallet_Error extends Exception {
	/**
	 * The HTTP status, 0 when nothing answered.
	 *
	 * @var int
	 */
	public $status;

	/**
	 * The error's code, such as amount_too_large.
	 *
	 * @var string
	 */
	public $reason;

	/**
	 * Keeps the status and the code beside the message.
	 *
	 * @param string $message Safe to show to the shop's staff.
	 * @param int    $status  HTTP status, 0 for no answer.
	 * @param string $reason  The code.
	 */
	public function __construct( $message, $status = 0, $reason = '' ) {
		parent::__construct( $message );
		$this->status = (int) $status;
		$this->reason = (string) $reason;
	}

	/** Whether jwallet may have done it all the same. Asking again with the same key is safe. */
	public function is_unknown() {
		return 0 === $this->status || $this->status >= 500 || 429 === $this->status;
	}
}
