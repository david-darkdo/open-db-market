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
- Keep sign-in and seller entry routes public intentional availability states until their real workflows are implemented; create a protected layout only alongside a real protected child to avoid duplicate root routes.
- Build RPC filters through the typed search-input helper, omitting absent filters to use database defaults rather than sending undefined.
