<?php
/**
 * Leaves nothing behind but the orders' own history.
 *
 * @package JWallet
 */

defined( 'WP_UNINSTALL_PLUGIN' ) || exit;

delete_option( 'woocommerce_jwallet_settings' );
delete_option( 'jwallet_connection_test' );
delete_option( 'jwallet_connection_live' );
