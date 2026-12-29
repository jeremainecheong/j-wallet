-- Receipts show the tax inside an order (0370), so the mailer reads its lines.
USE jwallet;

GRANT SELECT ON orders.order_lines TO mailer;
