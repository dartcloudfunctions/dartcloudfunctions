# Function transactions for suite accounting

`FunctionRepositoryImpl.inTransaction(tx)` uses the caller's PostgreSQL
transaction for function reads and writes. It never closes that transaction or
commits independently. The caller can therefore save a function and its measured
usage receipt atomically, or roll both back when admission or validation fails.

The existing pool constructor retains its connection ownership and behavior.
Both constructors use the same native SQL and function models. The transaction
constructor grants no tenant access: the suite operation adapter must verify
canonical membership, native tenant/project mappings and role before use, then
enforce payload, response, storage and operation bounds in the same transaction.
Provider deployments and file uploads need separate accounting for their remote
effects; this repository change does not authorize them.

Five real PostgreSQL tests cover paired commits, paired rollback, update/delete
rollback, default selection with shared reads, and continued transaction use
after a handled missing-record error. No schema or runtime enablement changes.

## Scoped draft operations

`SuiteFunctionStore` wraps the native repository on the resource journal's
transaction. Its verified principal fixes the tenant and project. Owners/admins
can manage drafts; viewers can read. Foreign IDs return no resource and cannot
be changed. Draft operations cannot manufacture deployment state, endpoints or
default functions, or alter a function with an active deployment. Cloud provider
work remains outside this synchronous transaction.

The storage callback measures complete native function rows, including code and
metadata. The caller must resolve current canonical membership, reserve resources
and buffer the bounded response before committing.

## Metered HTTP operations

The suite functions route offers list/read and owner/admin draft create, edit
and delete. Each request resolves canonical membership, fixes the native project
and actor from that principal, and uses `platform_suite_runtime` admission and
transactional receipts. Caller-supplied ownership or deployment fields are
rejected. Listing returns at most 50 summaries and an opaque ID cursor; source
files are available on individual reads. JSON requests and responses are bounded
to 1 MiB and request bodies have a five-second deadline.

Runtime operations require both suite access and operations configuration. The
default remains disabled. Before enabling, install the product resource journal
under the schema owner, grant narrow runtime DML, publish the shared runtime
package, and configure the separate resource authority and its workload policy.
No cloud deployment or upload is started inside these transactions. Customer
cloud deployment, frontend workflow, and deployed owner acceptance remain
separate release requirements.
