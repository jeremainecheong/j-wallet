<?php
/**
 * jwallet as WooCommerce sees it: settings, checkout and the Refund button.
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

/** The payment method. */
class JWallet_Gateway extends WC_Payment_Gateway {
	/** Sets the method up. */
	public function __construct() {
		$this->id                 = 'jwallet';
		$this->method_title       = 'jwallet';
		$this->method_description = __( 'Take cards and jwallet balances. Buyers pay on a checkout that opens over your shop, and refunds and disputes stay in step with your orders.', 'jwallet-for-woocommerce' );
		$this->icon               = plugins_url( 'assets/jwallet.svg', JWALLET_WC_FILE );
		$this->has_fields         = false;
		$this->supports           = array( 'products', 'refunds' );
		$this->init_form_fields();
		$this->init_settings();
		$this->title             = $this->get_option( 'title' );
		$this->description       = $this->get_option( 'description' );
		$this->order_button_text = __( 'Continue to payment', 'jwallet-for-woocommerce' );
		add_action( 'woocommerce_update_options_payment_gateways_' . $this->id, array( $this, 'process_admin_options' ) );
		add_action( 'woocommerce_receipt_' . $this->id, array( $this, 'pay_page' ) );
	}

	/** The settings page. */
	public function init_form_fields() {
		$this->form_fields = array(
			'enabled'     => array(
				'title'   => __( 'On or off', 'jwallet-for-woocommerce' ),
				'type'    => 'checkbox',
				'label'   => __( 'Offer jwallet at checkout', 'jwallet-for-woocommerce' ),
				'default' => 'no',
			),
			'mode'        => array(
				'title'       => __( 'Mode', 'jwallet-for-woocommerce' ),
				'type'        => 'select',
				'default'     => 'test',
				'options'     => array(
					'test' => __( 'Test: nobody is charged', 'jwallet-for-woocommerce' ),
					'live' => __( 'Live: real payments', 'jwallet-for-woocommerce' ),
				),
				'description' => __( 'In test mode pay with card 4242 4242 4242 4242, any later date and any code. Real cards are refused.', 'jwallet-for-woocommerce' ),
			),
			'test_public' => array(
				'title'       => __( 'Who sees test mode', 'jwallet-for-woocommerce' ),
				'type'        => 'checkbox',
				'label'       => __( 'Show it to every visitor', 'jwallet-for-woocommerce' ),
				'default'     => 'no',
				'description' => __( 'Left off, only signed-in shop staff see jwallet while it is in test mode, so you can try it in a shop that is already open.', 'jwallet-for-woocommerce' ),
			),
			'test_key'    => array(
				'title'       => __( 'Test key', 'jwallet-for-woocommerce' ),
				'type'        => 'jwallet_key',
				'default'     => '',
				'placeholder' => 'sk_test_...',
				'description' => __( 'From the jwallet dashboard, API keys.', 'jwallet-for-woocommerce' ),
			),
			'live_key'    => array(
				'title'       => __( 'Live key', 'jwallet-for-woocommerce' ),
				'type'        => 'jwallet_key',
				'default'     => '',
				'placeholder' => 'sk_live_...',
				'description' => __( 'You can leave this empty until you are ready.', 'jwallet-for-woocommerce' ),
			),
			'style'       => array(
				'title'       => __( 'Checkout', 'jwallet-for-woocommerce' ),
				'type'        => 'select',
				'default'     => 'popup',
				'options'     => array(
					'popup' => __( 'Opens over your shop', 'jwallet-for-woocommerce' ),
					'page'  => __( 'A page of its own', 'jwallet-for-woocommerce' ),
				),
				'description' => __( 'Both take cards and jwallet balances. On a page of its own, signed-in jwallet customers can also use their rewards.', 'jwallet-for-woocommerce' ),
			),
			'title'       => array(
				'title'   => __( 'Name at checkout', 'jwallet-for-woocommerce' ),
				'type'    => 'text',
				'default' => __( 'Card or jwallet', 'jwallet-for-woocommerce' ),
			),
			'description' => array(
				'title'   => __( 'Text at checkout', 'jwallet-for-woocommerce' ),
				'type'    => 'textarea',
				'css'     => 'max-width:400px;',
				'default' => __( 'Pay by card, or from your jwallet balance.', 'jwallet-for-woocommerce' ),
			),
			'api_url'     => array(
				'title'       => __( 'jwallet address', 'jwallet-for-woocommerce' ),
				'type'        => 'text',
				'default'     => 'http://localhost:3001',
				'description' => __( 'Where jwallet answers. The dashboard shows it next to the download.', 'jwallet-for-woocommerce' ),
			),
		);
	}

	/**
	 * A key's field. The key itself never goes back into the page.
	 *
	 * @param string $name  Field.
	 * @param array  $field Its definition.
	 */
	public function generate_jwallet_key_html( $name, $field ) {
		$id    = $this->get_field_key( $name );
		$saved = (string) $this->get_option( $name );
		$mode  = 'live_key' === $name ? 'live' : 'test';
		ob_start();
		?>
		<tr valign="top">
			<th scope="row" class="titledesc"><label for="<?php echo esc_attr( $id ); ?>"><?php echo esc_html( $field['title'] ); ?></label></th>
			<td class="forminp">
				<input class="input-text regular-input" type="password" autocomplete="off" name="<?php echo esc_attr( $id ); ?>" id="<?php echo esc_attr( $id ); ?>" value=""
					placeholder="<?php echo esc_attr( $saved ? substr( $saved, 0, 8 ) . '...' . substr( $saved, -4 ) : $field['placeholder'] ); ?>" />
				<?php if ( $saved ) : ?>
					<label style="margin-left:8px"><input type="checkbox" name="<?php echo esc_attr( $id ); ?>_forget" value="1" /> <?php esc_html_e( 'Remove', 'jwallet-for-woocommerce' ); ?></label>
				<?php endif; ?>
				<p class="description"><?php echo esc_html( $saved ? $this->connection_text( $mode ) : $field['description'] ); ?></p>
			</td>
		</tr>
		<?php
		return ob_get_clean();
	}

	/**
	 * How a mode's connection is doing, in one or two sentences.
	 *
	 * @param string $mode test or live.
	 */
	public function connection_text( $mode ) {
		$known = JWallet_Account::connection( $mode );
		if ( ! empty( $known['problem'] ) ) {
			/* translators: %s: reason */
			return sprintf( __( 'Not connected: %s', 'jwallet-for-woocommerce' ), $known['problem'] );
		}
		if ( empty( $known['account'] ) ) {
			return __( 'Not connected yet. Save to connect.', 'jwallet-for-woocommerce' );
		}
		$text = array( __( 'Connected.', 'jwallet-for-woocommerce' ) );
		if ( empty( $known['charges_enabled'] ) ) {
			$text[] = __( 'jwallet cannot take payments for you yet. Finish setting up your account in the jwallet dashboard.', 'jwallet-for-woocommerce' );
		}
		if ( empty( $known['secret'] ) ) {
			$text[] = __( 'jwallet cannot reach this site to tell it about payments, which needs a public https address. Orders are still marked paid when the buyer returns.', 'jwallet-for-woocommerce' );
		} elseif ( empty( $known['seen'] ) ) {
			$text[] = __( 'No message from jwallet yet. To check, send a test event from Webhooks in the jwallet dashboard.', 'jwallet-for-woocommerce' );
		} else {
			/* translators: %s: how long ago, such as 5 minutes */
			$text[] = sprintf( __( 'Last message from jwallet %s ago.', 'jwallet-for-woocommerce' ), human_time_diff( $known['seen'] ) );
		}
		return implode( ' ', $text );
	}

	/**
	 * Takes a key from the form. Empty keeps the saved one.
	 *
	 * @param string $name  Field.
	 * @param string $value What was typed.
	 * @throws Exception When it is not a key for this mode.
	 */
	public function validate_jwallet_key_field( $name, $value ) {
		$typed  = trim( (string) $value );
		$prefix = 'live_key' === $name ? 'sk_live_' : 'sk_test_';
		// WooCommerce has checked the form's nonce before it asks for fields.
		if ( ! empty( $_POST[ $this->get_field_key( $name ) . '_forget' ] ) ) { // phpcs:ignore WordPress.Security.NonceVerification.Missing
			return '';
		}
		if ( '' === $typed ) {
			return (string) $this->get_option( $name );
		}
		if ( 0 !== strpos( $typed, $prefix ) || ! preg_match( '/^[A-Za-z0-9_]+$/', $typed ) ) {
			/* translators: %s: how the key starts */
			throw new Exception( esc_html( sprintf( __( 'That key was not saved. This one starts with %s.', 'jwallet-for-woocommerce' ), $prefix ) ) );
		}
		return $typed;
	}

	/**
	 * The address must be https, or this machine: the key is sent to it.
	 *
	 * @param string $name  Field.
	 * @param string $value What was typed.
	 * @throws Exception When it is neither.
	 */
	public function validate_api_url_field( $name, $value ) {
		$url   = untrailingslashit( esc_url_raw( trim( (string) $value ) ) );
		$parts = wp_parse_url( $url );
		if ( empty( $parts['host'] ) || ( 'https' !== $parts['scheme'] && ! JWallet_Payments::can_return_to( $url ) ) ) {
			throw new Exception( esc_html__( 'The jwallet address must start with https://.', 'jwallet-for-woocommerce' ) );
		}
		return $url;
	}

	/** Saves, then connects what changed. */
	public function process_admin_options() {
		$old   = JWallet_Account::settings();
		$saved = parent::process_admin_options();
		$new   = JWallet_Account::settings();
		foreach ( array( 'test', 'live' ) as $mode ) {
			$before = isset( $old[ $mode . '_key' ] ) ? $old[ $mode . '_key' ] : '';
			$after  = isset( $new[ $mode . '_key' ] ) ? $new[ $mode . '_key' ] : '';
			if ( '' === $after ) {
				if ( $before ) {
					$this->with( $old, $mode );
				}
				continue;
			}
			try {
				JWallet_Account::connect( $mode );
			} catch ( JWallet_Error $error ) {
				JWallet_Account::remember( $mode, array( 'problem' => $error->getMessage() ) );
				/* translators: 1: test or live, 2: reason */
				WC_Admin_Settings::add_error( sprintf( __( 'jwallet (%1$s): %2$s', 'jwallet-for-woocommerce' ), $mode, $error->getMessage() ) );
			}
		}
		return $saved;
	}

	/**
	 * Disconnects with the key that was just taken out.
	 *
	 * @param array  $old  Settings before.
	 * @param string $mode test or live.
	 */
	private function with( array $old, $mode ) {
		$then = static function () use ( $old ) {
			return $old;
		};
		add_filter( 'pre_option_' . JWallet_Account::SETTINGS, $then );
		JWallet_Account::disconnect( $mode );
		remove_filter( 'pre_option_' . JWallet_Account::SETTINGS, $then );
	}

	/** Whether staff still have something to do before it can take payments. */
	public function needs_setup() {
		return '' === JWallet_Account::key( JWallet_Account::mode() );
	}

	/** Whether this buyer may choose it. */
	public function is_available() {
		if ( ! parent::is_available() || $this->needs_setup() || ! isset( JWallet_Payments::CURRENCIES[ get_woocommerce_currency() ] ) ) {
			return false;
		}
		return 'live' === JWallet_Account::mode() || 'yes' === $this->get_option( 'test_public' ) || current_user_can( 'manage_woocommerce' );
	}

	/** The text at checkout, which says so in test mode. */
	public function get_description() {
		$text = parent::get_description();
		return 'live' === JWallet_Account::mode() ? $text : trim( $text . ' ' . __( 'Test mode: nobody is charged. Use card 4242 4242 4242 4242.', 'jwallet-for-woocommerce' ) );
	}

	/**
	 * The buyer pressed the button.
	 *
	 * @param int $order_id Order.
	 */
	public function process_payment( $order_id ) {
		try {
			$jwallet = JWallet_Payments::alone( $order_id, array( 'JWallet_Payments', 'begin' ) );
			if ( 'completed' === $jwallet['status'] ) {
				JWallet_Payments::settle( $order_id );
			}
		} catch ( JWallet_Error $error ) {
			JWallet_Account::log( "Order {$order_id}: could not start the payment: {$error->getMessage()}" );
			wc_add_notice( __( 'We could not start the payment. You have not been charged. Please try again, or choose another way to pay.', 'jwallet-for-woocommerce' ), 'error' );
			return array( 'result' => 'failure' );
		}
		$order = wc_get_order( $order_id );
		if ( 'completed' === $jwallet['status'] ) {
			$next = $this->get_return_url( $order );
		} else {
			$next = 'page' === $this->get_option( 'style' ) ? $jwallet['checkout_url'] : $order->get_checkout_payment_url( true );
		}
		return array(
			'result'   => 'success',
			'redirect' => $next,
		);
	}

	/**
	 * Our part of the page a buyer pays an order on: the checkout opens over it.
	 *
	 * @param int $order_id Order.
	 */
	public function pay_page( $order_id ) {
		try {
			$jwallet = JWallet_Payments::alone( $order_id, array( 'JWallet_Payments', 'begin' ) );
		} catch ( JWallet_Error $error ) {
			wc_print_notice( __( 'We could not open the payment. You have not been charged. Please reload the page.', 'jwallet-for-woocommerce' ), 'error' );
			return;
		}
		$parts = wp_parse_url( $jwallet['checkout_url'] );
		$home  = $parts['scheme'] . '://' . $parts['host'] . ( isset( $parts['port'] ) ? ':' . $parts['port'] : '' );
		$back  = JWallet_Payments::return_url( wc_get_order( $order_id ) );
		wp_enqueue_script( 'jwallet-embed', $home . '/embed/v1.js', array(), null, true ); // phpcs:ignore WordPress.WP.EnqueuedResourceParameters.MissingVersion
		wp_enqueue_script( 'jwallet-pay', plugins_url( 'assets/pay.js', JWALLET_WC_FILE ), array( 'jwallet-embed' ), JWALLET_WC_VERSION, true );
		?>
		<p class="jwallet-pay">
			<a class="button alt wp-element-button" data-jwallet-order="<?php echo esc_attr( $jwallet['id'] ); ?>" data-jwallet-back="<?php echo esc_url( $back ); ?>" href="<?php echo esc_url( 'completed' === $jwallet['status'] ? $back : $jwallet['checkout_url'] ); ?>">
				<?php esc_html_e( 'Pay now', 'jwallet-for-woocommerce' ); ?>
			</a>
		</p>
		<?php
	}

	/**
	 * Whether Refund can send the money back by itself.
	 *
	 * @param WC_Order $order Order.
	 */
	public function can_refund_order( $order ) {
		return $order && $order->get_transaction_id() && $order->get_meta( JWallet_Payments::ORDER ) && parent::can_refund_order( $order );
	}

	/**
	 * Staff pressed Refund.
	 *
	 * @param int        $order_id Order.
	 * @param float|null $amount   How much.
	 * @param string     $reason   Why.
	 */
	public function process_refund( $order_id, $amount = null, $reason = '' ) {
		$order = wc_get_order( $order_id );
		if ( ! $this->can_refund_order( $order ) ) {
			return new WP_Error( 'jwallet', __( 'This order was not paid with jwallet.', 'jwallet-for-woocommerce' ) );
		}
		try {
			JWallet_Refunds::give( $order, $amount, $reason );
			return true;
		} catch ( JWallet_Error $error ) {
			return new WP_Error( 'jwallet', $error->is_unknown() ? __( 'jwallet did not answer, so we do not know if the money went back. Press Refund again with the same amount: it is never sent twice.', 'jwallet-for-woocommerce' ) : $error->getMessage() );
		}
	}
}
