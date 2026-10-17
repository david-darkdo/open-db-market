<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.
<!-- LOVABLE:END -->

- Keep preview sample inventory in a client-safe demo module, separate from persisted listing reads, so demo content is never mistaken for seller data.
- Keep seller tools under the managed authenticated layout and use the browser database client with owner RLS for writes; public showroom reads use anonymous server functions to keep drafts private.
- ProductSeller owns onboarding and the draft/media/publication workflow, using existing database guards as authoritative validation.
- Build RPC filters through the typed search-input helper, omitting absent filters to use database defaults rather than sending undefined.
- Schema source of truth is versioned SQL migrations under drizzle/migrations (drizzle/schema.ts stays blank); never hand-edit the journal.
- Money is always stored with an ISO 4217 currency_code; NGN is the configured default market, not a universal assumption.
- Published listings are protected by the published_listing_integrity trigger: primary image and required attributes cannot be deleted while published.
