<?php
/**
 * Plugin Name: jwallet for WooCommerce
 * Description: Take cards and jwallet balances at your WooCommerce checkout. Refunds, disputes and a safe test mode included.
 * Version: 1.0.0
 * Author: jwallet
 * License: GPL-2.0-or-later
 * License URI: https://www.gnu.org/licenses/gpl-2.0.html
 * Text Domain: jwallet-for-woocommerce
 * Requires at least: 6.4
 * Requires PHP: 7.4
 * Requires Plugins: woocommerce
 * WC requires at least: 8.2
 * WC tested up to: 11.4
 *
 * @package JWallet
 */

defined( 'ABSPATH' ) || exit;

define( 'JWALLET_WC_VERSION', '1.0.0' );
define( 'JWALLET_WC_FILE', __FILE__ );

add_action(
	'before_woocommerce_init',
	static function () {
		if ( class_exists( \Automattic\WooCommerce\Utilities\FeaturesUtil::class ) ) {
			\Automattic\WooCommerce\Utilities\FeaturesUtil::declare_compatibility( 'custom_order_tables', __FILE__, true );
			\Automattic\WooCommerce\Utilities\FeaturesUtil::declare_compatibility( 'cart_checkout_blocks', __FILE__, true );
		}
	}
);

add_action(
	'plugins_loaded',
	static function () {
		if ( ! class_exists( 'WC_Payment_Gateway' ) ) {
			return;
		}
		require_once __DIR__ . '/includes/class-jwallet-error.php';
		require_once __DIR__ . '/includes/class-jwallet-api.php';
		require_once __DIR__ . '/includes/class-jwallet-account.php';
		require_once __DIR__ . '/includes/class-jwallet-payments.php';
		require_once __DIR__ . '/includes/class-jwallet-refunds.php';
		require_once __DIR__ . '/includes/class-jwallet-disputes.php';
		require_once __DIR__ . '/includes/class-jwallet-webhook.php';
		require_once __DIR__ . '/includes/class-jwallet-gateway.php';

		add_filter(
			'woocommerce_payment_gateways',
			static function ( $gateways ) {
				$gateways[] = 'JWallet_Gateway';
				return $gateways;
			}
		);
		add_action( 'woocommerce_api_jwallet', array( 'JWallet_Webhook', 'receive' ) );
		add_action( 'woocommerce_api_jwallet_return', array( 'JWallet_Payments', 'welcome_back' ) );
		add_filter( 'woocommerce_cancel_unpaid_order', array( 'JWallet_Payments', 'look_before_cancelling' ), 20, 2 );
	}
);

add_action(
	'woocommerce_blocks_loaded',
	static function () {
		if ( ! class_exists( \Automattic\WooCommerce\Blocks\Payments\Integrations\AbstractPaymentMethodType::class ) ) {
			return;
		}
		add_action(
			'woocommerce_blocks_payment_method_type_registration',
			static function ( $registry ) {
				require_once __DIR__ . '/includes/class-jwallet-blocks.php';
				$registry->register( new JWallet_Blocks() );
			}
		);
	}
);

add_filter(
	'plugin_action_links_' . plugin_basename( __FILE__ ),
	static function ( $links ) {
		$url = admin_url( 'admin.php?page=wc-settings&tab=checkout&section=jwallet' );
		return array_merge( array( '<a href="' . esc_url( $url ) . '">' . esc_html__( 'Settings', 'jwallet-for-woocommerce' ) . '</a>' ), $links );
	}
);
