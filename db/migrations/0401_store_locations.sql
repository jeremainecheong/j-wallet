-- What 0341 could not do yet on an empty database: a store's location, now that 0390 has made locations. Databases that
-- ran the first version of 0341 already have both.
USE jwallet;

ALTER TABLE orders.stores ADD CONSTRAINT IF NOT EXISTS stores_location_id_fkey FOREIGN KEY (location_id) REFERENCES onboarding.locations (id);

-- The mailer says where to pick an order up.
GRANT SELECT ON onboarding.locations TO mailer;
