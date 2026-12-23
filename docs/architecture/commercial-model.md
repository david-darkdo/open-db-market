# Zitro Market commercial architecture

## Current commercial authority

**Promote Listing (PPC)** is the active paid visibility product. PPC purchase, funding,
campaign state, promotion entitlement, and ranking are the current commercial flow.

## Legacy seller subscriptions

The former seller subscription purchase/renewal/expiry business model is **RETIRED —
NON-OPERATIONAL**. Do not introduce new subscription checkout, renewal, plan purchase,
or expiry workflows.

## Shared infrastructure that remains active

Some older functions and tables retain operational dependencies. Names such as
`seller_entitlement`, `seller_subscriptions`, and subscription-linked refresh helpers
must not be removed merely because they contain legacy terminology. Before changing
them, trace their callers and distinguish shared infrastructure from retired commercial
workflows. Preserve Coin, wallet, settlement, payment, webhook, and audit history.

## PPC integration

Any active paid visibility or refresh policy must be sourced from current PPC state,
not by reviving retired subscription checkout. Where an inherited helper still provides
a shared technical capability, retain it behind a clearly documented compatibility
boundary until a tested PPC-native replacement exists.

## Historical reference

Legacy subscription rows and historical code are retained for audit, reconciliation,
and backward compatibility. Historical records are not evidence that subscription
purchasing should be re-enabled.
