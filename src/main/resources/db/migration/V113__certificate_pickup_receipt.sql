-- Manual completion alone does not prove receipt. Keep historical rows unchanged.
ALTER TABLE service_request ADD COLUMN pickup_requirements VARCHAR(120) NULL;
ALTER TABLE service_request ADD COLUMN picked_up_at TIMESTAMP NULL;
