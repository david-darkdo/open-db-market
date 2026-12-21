# Implementation Ownership and Change Control

**Status:** Mandatory project-wide engineering policy  
**Applies to:** Every human contributor, AI agent, automation, contractor, and implementation workspace working in this repository or against its connected services.  
**Purpose:** Prevent concurrent work from overwriting, weakening, bypassing, or unintentionally reversing another contributor's verified implementation.

## 1. Governing principle

An implementation assignment grants authority to change only the explicitly assigned scope. It does not grant ownership of the whole platform.

Every contributor must preserve existing intended behaviour outside their assignment. A change is not acceptable merely because it makes the assigned feature work; it must also avoid regressions to unrelated features, security boundaries, data integrity, billing, and production operations.

When two assignments overlap or a dependency is unclear, contributors must coordinate before making a potentially conflicting change. Do not silently choose one implementation and discard the other.

## 2. Establish ownership before work begins

Every implementation task must identify:

- **Objective:** the exact user-visible or system-level outcome.
- **Owned scope:** routes, components, services, database objects, migrations, configuration, workflows, or integrations the task may change.
- **Protected scope:** known areas that must not be changed by this task.
- **Dependencies:** shared files, functions, tables, policies, triggers, APIs, or workflows that may be involved.
- **Acceptance criteria:** observable conditions that establish completion.
- **Verification:** tests, checks, queries, or production-safe observations required before declaring completion.

If the assignment does not define a necessary boundary, inspect the current implementation and ask for clarification before making a broad or destructive change.

## 3. Mandatory pre-change inspection

Before editing:

1. Read this policy and the relevant project instructions.
2. Inspect the latest target branch and working tree state available to you.
3. Review recent commits and any open pull requests or concurrent assignments that touch the same area.
4. Read the complete relevant implementation, not just a search snippet.
5. Trace callers, dependencies, database constraints, RLS policies, triggers, scheduled jobs, webhooks, and downstream consumers where relevant.
6. Identify existing behaviour that must remain intact.
7. Confirm the exact repository, branch, backend project, and deployment target. Never assume similarly named projects or environments are interchangeable.

Do not rely on stale notes, old screenshots, previous agent summaries, or guessed file paths when current source can be inspected.

## 4. Concurrent work and protected changes

When another contributor is implementing a separate task:

- Do not reset, revert, overwrite, cherry-pick over, squash away, or otherwise discard their work without explicit coordination and authorization.
- Do not replace an entire shared file when a narrow edit will preserve unrelated changes.
- Do not rename, remove, disable, or redesign an unfamiliar function, component, migration, policy, trigger, or workflow merely because it appears redundant.
- Do not “clean up” unrelated code as part of a narrowly scoped task.
- Do not modify another task's acceptance criteria or implementation boundary.
- Preserve all verified work already present in the latest branch, including work that is not yet deployed.

If the same file must be edited by multiple contributors, coordinate a single integrated edit or separate the work into non-overlapping commits/patches. Re-fetch the latest file immediately before writing and reconcile the current diff. Never submit a stale full-file replacement.

## 5. Conflict and escalation protocol

Pause before making a material change when:

- Two assignments require incompatible behaviour in the same component or database object.
- A required fix would alter another contributor's owned scope.
- A migration may duplicate or conflict with another migration.
- A shared function or policy cannot be changed safely without affecting another feature.
- The correct production project, branch, data contract, or billing boundary is uncertain.
- The implementation appears to require weakening authentication, authorization, RLS, validation, auditability, or financial controls.

Report the conflict with:
1. Exact file/database object/API involved.
2. The two behaviours or requirements that conflict.
3. The smallest viable options.
4. The expected impact and risk of each option.
5. A recommendation and the decision needed.

Do not resolve a material ownership conflict by silently bypassing a guard, duplicating logic, weakening security, or changing the other task's work.

## 6. Git and branch discipline

- Use the designated repository and the explicitly designated branch for the task.
- Prefer a dedicated feature branch and pull request for changes that need review or may overlap with ongoing work.
- Keep commits focused and descriptive.
- Inspect the complete diff before committing and again before merging.
- Never force-push, rewrite shared history, reset a shared branch, or delete another contributor's branch as a routine workflow.
- Do not push generated build output, secrets, credentials, local environment files, or unrelated formatting churn.
- If a branch has advanced since your last inspection, rebase/merge only through the project's agreed workflow; do not overwrite the newer head.
- If a write is rejected because the branch head changed, fetch the latest state and reconcile. Do not retry with force.

A pull request should state the task scope, protected areas, files and database objects changed, migration implications, tests run, known limitations, and deployment status.

## 7. Database and migration safety

Database changes require extra care because multiple features may share the same schema and backend.

- Inspect the current migration sequence and live schema before adding a migration.
- Add a new forward migration; never rewrite or delete an applied historical migration to make the history appear cleaner.
- Check whether functions, triggers, indexes, constraints, grants, policies, or enum values already exist before creating or replacing them.
- Avoid duplicate triggers, overlapping policies, shadow functions, and competing sources of truth.
- Preserve row-level security and server-side authorization. Frontend visibility is not a security boundary.
- Preserve data and make migrations safe to retry where practical.
- Prefer additive, reversible changes when they satisfy the requirement.
- Do not reset, truncate, seed, or bulk-update a shared or production database for convenience.
- Do not run destructive or multi-actor tests against a shared production backend.
- Verify the intended backend project reference before every database operation; never infer it from a display name.

For financial, wallet, settlement, subscription, promotion, or entitlement work, trace the full lifecycle and ledger effects. Do not merge separate billing scopes or bypass existing approval, reconciliation, reservation, or audit controls.

## 8. Security, authorization, and data integrity

No task may weaken or bypass:

- Authentication and session validation.
- Server-side ownership checks.
- Role and permission checks.
- RLS policies and database grants.
- Input validation and trusted state transitions.
- Storage/media ownership and access controls.
- Financial ledger, idempotency, reconciliation, and audit controls.
- Rate limits, abuse protections, and webhook verification.

A UI change must not be treated as proof of server-side security. Verify protected reads and writes at the authoritative server/database layer.

If a legitimate requirement appears to conflict with a security control, preserve the control and escalate for an explicit design decision.

## 9. Validation before completion

Before declaring a task complete:

1. Review the full diff and confirm every changed file belongs to the assignment.
2. Check for accidental deletions, unrelated rewrites, duplicated logic, stale imports, and changed contracts.
3. Run the relevant unit, integration, type, lint, build, and regression checks available for the task.
4. Verify migration ordering and inspect generated SQL where applicable.
5. Verify relevant authorization and ownership behaviour, not just the happy-path UI.
6. Confirm unrelated protected workflows remain unchanged.
7. Record tests that could not be run and why.
8. Distinguish clearly between code committed, CI passed, deployed, and independently verified in production.

A successful commit is not proof of a successful deployment. A successful deployment is not proof that every acceptance criterion works.

## 10. Deployment and production discipline

- Deploy only through the repository's designated production pipeline and authorized deployment path.
- Do not introduce an alternate local deployment route unless explicitly approved.
- Confirm the target branch, environment, backend project, and deployment service before initiating deployment.
- Do not deploy an unrelated or partially integrated branch to production.
- Preserve concurrent deployment work and do not overwrite another contributor's active release.
- After deployment, verify the actual production version and the specific behaviour changed.
- If verification fails, report the observed failure and follow the agreed rollback or repair procedure. Do not claim success based only on a green build.

## 11. Required implementation handoff

Every completed assignment must provide a concise handoff containing:

- **Task and scope:** what was changed and what was intentionally left untouched.
- **Files and objects:** routes, components, functions, tables, policies, triggers, migrations, and configuration affected.
- **Git record:** branch, commit SHA, and pull request URL where applicable.
- **Validation:** exact checks/tests run and their outcomes.
- **Database impact:** migration status and any required operational step.
- **Deployment:** not started, pending, deployed, or production-verified; include evidence where available.
- **Known limitations:** unresolved issues, untested paths, and follow-up dependencies.
- **Conflict disclosure:** any concurrent work or protected area that was encountered.

Never report “done,” “live,” “fixed,” or “production-ready” unless the corresponding state has actually been verified. If only code was committed, say “committed; deployment not verified.”

## 12. README and project-instruction requirement

This document is the authoritative, detailed change-control policy. The repository README and agent/project instructions should link to it rather than duplicating a competing version of the rules.

Every contributor must read and follow this document before making changes. If another instruction conflicts with this policy, pause and resolve the conflict with the project owner rather than silently ignoring either instruction.

## 13. Final rule

**Protect the platform while changing the assigned feature.** Make the smallest complete change that satisfies the task, preserve all unrelated verified behaviour, and coordinate before crossing another contributor's ownership boundary.
