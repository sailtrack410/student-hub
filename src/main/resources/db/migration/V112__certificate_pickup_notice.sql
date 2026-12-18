-- Existing applications retain manual processing until a pickup notice is recorded.
ALTER TABLE service_request ADD COLUMN pickup_location VARCHAR(120) NULL;
ALTER TABLE service_request ADD COLUMN pickup_time VARCHAR(120) NULL;
