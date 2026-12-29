<?php
// Fills the throwaway shop: things to sell, flat shipping, and one checkout of each kind.
update_option( 'permalink_structure', '/%postname%/' );
update_option( 'woocommerce_currency', 'USD' );
update_option( 'woocommerce_default_country', 'US:NY' );
update_option( 'woocommerce_coming_soon', 'no' );
update_option( 'woocommerce_store_pages_only', 'no' );
update_option( 'woocommerce_enable_guest_checkout', 'yes' );
update_option( 'woocommerce_onboarding_profile', array( 'skipped' => true ) );
WC_Install::create_pages();
foreach ( array( 'Linen apron' => '48.00', 'Moss green throw' => '120.50', 'Beeswax thread' => '6.25' ) as $name => $price ) {
	$product = new WC_Product_Simple();
	$product->set_name( $name );
	$product->set_slug( sanitize_title( $name ) );
	$product->set_regular_price( $price );
	$product->set_manage_stock( true );
	$product->set_stock_quantity( 500 );
	$product->set_virtual( true );
	$product->save();
}
wp_insert_post(
	array(
		'post_title'   => 'Classic checkout',
		'post_name'    => 'classic-checkout',
		'post_content' => '[woocommerce_checkout]',
		'post_status'  => 'publish',
		'post_type'    => 'page',
	)
);
flush_rewrite_rules( true );
