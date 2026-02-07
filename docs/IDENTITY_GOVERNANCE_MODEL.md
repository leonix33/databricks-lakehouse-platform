# Identity, Governance, and Write Policy (SME Reference)

## Human Write Restrictions

**Policy**
- Human users are read‑only in domain catalogs across all environments.
- Human writes are allowed only in designated sandbox areas.
- Production writes are performed only by service principals (SPNs).

## Workspace Strategy

- Workspaces by environment: `ws-sandbox`, `ws-dev`, `ws-uat`, `ws-prod`
- Domain isolation is enforced via Unity Catalog permissions and storage credentials.

## RBAC Group Model (SCIM‑Managed)

### Platform Groups
- `platform_admins`
- `platform_engineers`

### Domain Groups (per domain)
- `<domain>_admins`
- `<domain>_writers`
- `<domain>_readers`

### Shared Groups
- `bronze_readers`

## Service Principals (Writes)

- Separate SPNs per domain and environment
- Examples: `spn-core-dev`, `spn-core-prod`
- SPNs are granted write privileges on domain catalogs
- Human users retain read‑only access

## Sandbox Pattern (Human Writes)

- Sandbox catalog per environment: `sandbox_<env>`
- Common schema per environment: `common_work_<env>`
- All ad‑hoc testing and validation goes here
- Auto‑cleanup recommended (30‑day retention via scheduled job)

## Delegation Boundary

- Platform team manages SCIM, base grants, and cross‑domain access
- Domain teams manage data products and pipelines within domain boundaries

## Bronze Contract

- Bronze layer guarantees ingestion and structure only
- No KPI or business semantics are guaranteed at Bronze

## Storage Strategy (Environment Isolation)

- Separate buckets per environment (preferred)
- If not, enforce strict prefixes per environment
- Standard path: `/<domain>/<layer>/<dataset>/...`
