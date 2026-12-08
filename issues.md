# Issues

## 2026-12-08 - Resume verification: no open execution blocker

- **Evidence:** Clean deploy exited 0; final `scripts/verify.sh --env-file /tmp/opencode/sdb-verify/env` exited 0 with **PASS=75 FAIL=0 BLOCKED=0**.
- **Report:** `/tmp/opencode/sdb-verify/home/reports/verify-20261208T012108Z.md`; supplementary regression evidence is in `resume-20261208T012108Z.md` in the same directory.
- **Disposition:** The historical Docker-access blocker remains resolved. No privilege escalation or host infrastructure changes were required.

## 2026-12-08 - Secret redaction argument exposure corrected

- **Observed:** The redactor previously supplied secret values as Python process arguments; the verifier also fell back to unredacted diagnostic output if redaction failed. Container-only argument checks did not cover this host-side path.
- **Resolution:** Python now reads secret files directly, receiving paths only. Redaction read failures withhold output and make the verification case fail.
- **Verification:** `tests/shell/test_secrets.sh` passed redaction, invocation-argument inspection, pre-generation missing-file handling, and fail-closed read-error cases. Final suite passed; all six final report artifacts passed the known-secret scan.
- **Status:** RESOLVED.

## 2026-12-08 - Fixed-name validation cleanup collision corrected

- **Observed:** Test setup and EXIT cleanup unconditionally removed a container named `spicedb-validation-unrelated`, risking removal of a pre-existing resource with that name.
- **Resolution:** Sentinel containers now use Docker-generated names, a recorded container ID, and a per-run ownership label checked before removal. Cleanup has no fixed-name deletion.
- **Verification:** A separate test-owned container using the old fixed name survived the final 75-case suite and EXIT cleanup with its ID and label intact; it was then removed by its recorded ID. Isolated lifecycle cleanup also passed.
- **Status:** RESOLVED.

## 2026-12-07 - Docker daemon access resolved in execution environment

- **Area:** deploy/verify runtime checks
- **Observed:** Docker daemon access was initially unavailable, then became available for the current user.
- **Resolution:** Full live verification executed successfully with an external env file; `scripts/verify.sh` reported PASS=72 FAIL=0 BLOCKED=0, covering deployment, migration, TLS, API auth, authorization, caveats, consistency, persistence, destruction, and benchmark measurement.
- **Security note:** No host infrastructure changes or privilege escalation were attempted.

## Native SpiceDB security capability investigation — updated 2026-12-08

- **Evidence:** Inspected the pinned binary with `docker run --rm --network none authzed/spicedb:v1.57.0 serve --help`; exercised the deployed service in the final 75-case verification run. CLI help inspection alone does not establish support for undocumented mechanisms.
- **Credential file loading / OVR-001:** The pinned CLI advertises `--grpc-preshared-key` and `--datastore-conn-uri`, with no corresponding native credential-file flags shown. Native preshared-key file loading remains UNVERIFIED. The implementation reads the dedicated API key file and writes a mode-600 generated `spicedb.env` under `SPICEDB_SECRETS`; Compose delivers that key into the server environment under OVR-001. The datastore URI is password-free and selects `sslmode=verify-full`, CA trust, and `passfile=/run/secrets/pgpass`; PostgreSQL credentials use PGPASSFILE. **Impact/handling:** The API key remains available to container/daemon administrators through the environment. Its file stays restricted, and it is excluded from arguments/logs/reports. A stronger native key-file mechanism is not claimed.
- **mTLS for SpiceDB API clients:** UNVERIFIED / NOT IMPLEMENTED. The inspected gRPC flags advertise server certificate/key paths but no client-CA requirement; the deployed path uses verified server TLS plus an API key. **Impact/handling:** Caller access is authenticated by the API key, not client certificates; APIs remain loopback-only. mTLS support is not claimed.
- **Credential and certificate rotation/reload:** UNVERIFIED. The final suite verifies preservation across redeploy and recovery after restart, not rotation or hot reload; no reload mechanism was established by CLI help. **Impact/handling:** Do not rely on live reload; verify any future rotation procedure on an isolated stack before use.
- **API privilege separation (admin vs normal):** UNVERIFIED / NOT CLAIMED. The preshared-key configuration does not demonstrate API role separation. **Impact/handling:** Key possession authenticates API access but is not an administrative role boundary. This environment remains synthetic/local; relationship authorization is checked separately, including a valid-key/unauthorized-subject denial.
