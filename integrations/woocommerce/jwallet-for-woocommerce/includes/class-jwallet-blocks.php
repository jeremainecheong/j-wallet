<?php
/**
 * jwallet in the checkout made of blocks.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

use Automattic\WooCommerce\Blocks\Payments\Integrations\AbstractPaymentMethodType;

/** The same payment method, for the newer checkout. */
final class JWallet_Blocks extends AbstractPaymentMethodType {
	/**
	 * The method's id.
	 *
	 * @var string
	 */
	protected $name = 'jwallet';

	/**
	 * The method itself.
	 *
	 * @var JWallet_Gateway|null
	 */
	private $gateway;

	/** Reads the settings. */
	public function initialize() {
		$this->settings = JWallet_Account::settings();
	}

	/** The one WooCommerce already made. */
	private function gateway() {
		if ( ! $this->gateway ) {
			$all           = WC()->payment_gateways()->payment_gateways();
			$this->gateway = isset( $all['jwallet'] ) ? $all['jwallet'] : new JWallet_Gateway();
		}
		return $this->gateway;
	}

	/** Whether to load it. */
	public function is_active() {
		return $this->gateway()->is_available();
	}

	/** The script that draws it. */
	public function get_payment_method_script_handles() {
		wp_register_script( 'jwallet-blocks', plugins_url( 'assets/blocks.js', JWALLET_WC_FILE ), array( 'wc-blocks-registry', 'wc-settings', 'wp-element', 'wp-html-entities' ), JWALLET_WC_VERSION, true );
		return array( 'jwallet-blocks' );
	}

	/** What that script needs to know. */
	public function get_payment_method_data() {
		return array(
			'title'       => $this->gateway()->get_title(),
			'description' => $this->gateway()->get_description(),
			'button'      => $this->gateway()->order_button_text,
			'icon'        => plugins_url( 'assets/jwallet.svg', JWALLET_WC_FILE ),
			'supports'    => $this->gateway()->supports,
		);
	}
}
