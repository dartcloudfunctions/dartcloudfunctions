-- Additive product-owned resource journal. Runtime DML grants are applied by
-- the schema-owner rollout; no customer receives direct database access.
BEGIN;
CREATE TABLE aortem_suite_resource_attempts (
  id uuid PRIMARY KEY,
  organization_id uuid NOT NULL REFERENCES aortem_suite_tenants(organization_id),
  operation text NOT NULL CHECK(operation IN ('read','write','evaluate','api_request','management','manual')),
  status text NOT NULL CHECK(status IN ('prepared','admitted','committed','reconciled','denied')),
  maximum_storage bigint CHECK(maximum_storage BETWEEN 0 AND 26214400),
  maximum_outbound bigint CHECK(maximum_outbound BETWEEN 0 AND 134217728),
  stored_growth bigint NOT NULL DEFAULT 0 CHECK(stored_growth>=0),
  remaining_storage bigint NOT NULL DEFAULT 0 CHECK(remaining_storage>=0 AND remaining_storage<=stored_growth),
  outbound_bytes bigint NOT NULL DEFAULT 0 CHECK(outbound_bytes>=0),
  created_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  CHECK(stored_growth<=coalesce(maximum_storage,0)),
  CHECK(outbound_bytes<=coalesce(maximum_outbound,0)),
  CHECK(status NOT IN ('admitted','committed') OR (maximum_storage IS NOT NULL AND maximum_outbound IS NOT NULL)),
  CHECK(status IN ('committed','reconciled') OR (stored_growth=0 AND outbound_bytes=0))
);
CREATE INDEX aortem_suite_resource_attempts_org ON aortem_suite_resource_attempts(organization_id,created_at,id);
CREATE TABLE aortem_suite_storage_deletions (
  id uuid PRIMARY KEY,
  operation_id uuid NOT NULL REFERENCES aortem_suite_resource_attempts(id),
  allocation_id uuid NOT NULL REFERENCES aortem_suite_resource_attempts(id),
  released_bytes bigint NOT NULL CHECK(released_bytes BETWEEN 1 AND 26214400),
  reconciled boolean NOT NULL DEFAULT false,
  created_at timestamptz NOT NULL DEFAULT clock_timestamp()
);
REVOKE ALL ON aortem_suite_resource_attempts,aortem_suite_storage_deletions FROM PUBLIC;
COMMIT;
