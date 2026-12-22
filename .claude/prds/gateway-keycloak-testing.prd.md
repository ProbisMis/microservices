# Gateway Testing with Keycloak

## Problem
The developer has no way to test the services through the API Gateway with real Keycloak tokens. Every check so far has called the services on their own ports and skipped OAuth2 entirely. Problems with authentication or routing at the gateway, the only way clients actually reach the services, therefore go unnoticed until someone calls it by hand.

## Evidence
- The end-to-end check for the GlobalExceptionHandler work (US-017) had to skip the gateway because no token could be obtained.
- The Keycloak client secret is not in the repo; the API tester agent only documents a placeholder, so getting a token needs manual Keycloak setup.
- Whether gateway problems have reached users or caused bugs: Assumption — needs validation via running the gateway tests once and recording any failures.

## Users
- **Primary**: the developer of this project, checking that a change works end to end through the gateway after a `docker compose up`.
- **Not for**: end users, CI pipelines (for now), or people administering Keycloak.

## Hypothesis
We believe **a repeatable test run through the gateway with real Keycloak tokens** will **catch authentication and routing problems early** for **the developer**.
We'll know we're right when **one command gets a token and checks every gateway route (product, order, inventory), with 401 when there's no token and the expected status codes with one**.

## Success Metrics
| Metric | Target | How measured |
|---|---|---|
| Manual steps needed to get a token after a fresh start | 0 | Run `docker compose down -v` then `up`, then the test command |
| Gateway routes covered with a token | 3 of 3 (product, order, inventory) | Test report |
| Calls without a token rejected | 401 on every route | Test report |
| PRD error cases passing through the gateway | 404, 409 duplicate, 409 insufficient stock | Test report |
| Time for the whole run | TBD — needs validation via first run | Timing the command |

## Scope
**MVP** — A fresh stack gets a working token without manual Keycloak setup. One command then runs, through the gateway on :9000, a success case for each route, the 404/409/409 error cases, and a no-token case expecting 401, and reports pass or fail for each.

**Out of scope**
- User login with passwords (authorization code flow): machine-to-machine tokens are enough to test the gateway.
- Roles and permissions: the gateway only checks that the token is valid today.
- Running in CI: local use comes first.
- Load and performance testing: a separate concern.
- Tests for the Keycloak admin console: not part of the request path.

## Delivery Milestones
<!-- Status: pending | in-progress | complete -->

| # | Milestone | Outcome | Status | Plan |
|---|---|---|---|---|
| 1 | Token without manual setup | After a fresh `docker compose up`, the developer can get a valid token right away | complete | — |
| 2 | Gateway test run | One command checks every route plus the error and no-token cases through :9000 and reports the results | complete | — |

## Open Questions
- [x] Should the client secret be committed for local dev, or created by a script when the stack starts? → Committed in a realm file, local-dev only.
- [x] Is client credentials (machine to machine) enough, or are tokens for a real user needed too? → Client credentials is enough for now.
- [x] Should the tests be a shell script, an update to the API tester agent, or a Java test suite? → Shell script.

## Risks
| Risk | Likelihood | Impact | Mitigation |
|---|---|---|---|
| A committed secret ends up used outside local dev | Low | Medium | Use it only for the local realm and say so clearly |
| Keycloak is slow to start, so token requests fail at first | High | Low | Wait until Keycloak is ready before running tests |
| Tests depend on leftover data and pass or fail at random | Medium | Medium | Each run creates and cleans up its own data |
| The realm setup changes in Keycloak but not in the repo | Medium | Medium | Keep the realm setup under version control |

---
*Status: COMPLETE — both milestones delivered; 14 of 14 gateway checks pass on a fresh stack.*
