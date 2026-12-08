---
name: revenuehog-experiments
description: 'Sign in to the RevenueHog dashboard from the terminal and run paywall SKU A/B tests against it: device-flow login (no API key), then set the products each entitlement offers, create and start experiments, reweight or pause them, read results with Wilson intervals and SRM health, and conclude by promoting a winner. Use when the user says "/revenuehog-experiments", "set up an A/B test for my paywall", "test annual first against monthly first", "which paywall variant is winning", "change what my paywall offers", "log in to RevenueHog", or asks to run or read a pricing/offer experiment.'
user_invocable: true
model: opus
---

# Run paywall SKU experiments from the terminal

RevenueHog can serve the product list a paywall shows, per entitlement, and
split that list into variants for an A/B test. This skill is the operator side
of that: sign in, edit the offer sets, run the experiment, read the result.

It does NOT touch app code. Wiring an app to fetch its SKUs is
[[revenuehog-paywall]]; first-time SDK setup is [[revenuehog-integration]].
If the app is not fetching server-driven SKUs yet, no experiment you create
here will reach a single user, so check that first.

## Sign in

There is no API key. A terminal authenticates with the OAuth 2.0 device
authorization grant: it prints a code, a human approves it in a browser that
is already signed in, and the poll returns an ordinary session token.

```sh
scripts/rh.sh login
```

It prints a URL and a code, waits, and caches the token at
`~/.revenuehog/token.json` (mode 600). Show the user the URL and the code and
let them approve. Do not try to approve it yourself and do not ask for their
password. A device the user did not knowingly approve is the one thing this
flow exists to prevent.

The token is a **session token, not an API key**: it expires (about a week),
dies when the user logs out of the dashboard everywhere, and must never be
written into a repo, a CI secret, or an env file. On a 401, run `login` again.

Everything else goes through the same helper, which attaches the token:

```sh
scripts/rh.sh whoami                       # who this token is
scripts/rh.sh apps                         # appId  bundleId  name
scripts/rh.sh get  /api/mobile/paywall?appId=<id>
scripts/rh.sh put  /api/mobile/paywall '<json>'
scripts/rh.sh logout
```

Point it at a local dev server with `RH_API=http://localhost:3002`. Default is
`https://revenuehog.dev`.

## Find the app

`scripts/rh.sh apps` lists `appId  bundleId  name` for every app in the
workspace, including ones still in review. Match on the **bundle id** from the
local project (`PRODUCT_BUNDLE_IDENTIFIER` in an Xcode project, `ios.bundleIdentifier`
in `app.json`, `applicationId` in `build.gradle`), never on a name. Every call
below takes the `appId`.

## The model

Four things, in this order:

- **Entitlement**: a key like `pro` or `plus`. The app asks for SKUs *by
  entitlement*. It is a label for an offer set, NOT an entitlement engine:
  RevenueHog never decides whether a user is subscribed. StoreKit does.
- **Defaults**: the ordered SKU list that entitlement serves when no
  experiment is running. This is the safe, boring thing to edit.
- **Experiment**: a split of that entitlement into variants, with weights.
- **Variant**: an ordered SKU list plus a weight. Exactly one is the control.

A SKU is `{ "productId": "...", "kind": "subscription" | "iap" }`. Order is
meaningful: it is the order the app is required to render, so "annual first"
versus "monthly first" is a real experiment.

## Read the current state

```sh
scripts/rh.sh get "/api/mobile/paywall?appId=$APP"
```

Returns `entitlements`, `experiments` (with cheap per-variant `assigned` /
`exposed` counts), and `catalog`, the mirror of the app's App Store Connect
products, which is where valid product ids come from. Add
`&experimentId=<id>` for full results (see below). It costs a bounded scan, so
never fetch it in a loop.

Stale catalog? `{"appId":..., "op":"refreshCatalog"}` re-pulls from App Store
Connect. It 409s if the org has no ASC credentials on file.

## Edit what an entitlement offers

```sh
scripts/rh.sh put /api/mobile/paywall '{
  "appId": "'$APP'", "op": "upsertEntitlement", "key": "pro",
  "skus": [{"productId": "app_pro_annual",  "kind": "subscription"},
           {"productId": "app_pro_monthly", "kind": "subscription"}]
}'
```

Creates the entitlement if absent. A product id the catalog has not seen is a
**warning, not an error** (the catalog can lag ASC by a day). The response
carries `warnings`; surface them, they usually mean a typo. `deleteEntitlement`
takes just `key`.

## Create and start an experiment

```sh
scripts/rh.sh put /api/mobile/paywall '{
  "appId": "'$APP'", "op": "createExperiment",
  "entitlement": "pro", "name": "Monthly first", "durationDays": 14,
  "variants": [
    {"key": "control",       "weightPct": 50, "isControl": true,  "skus": []},
    {"key": "monthly_first", "weightPct": 50, "isControl": false,
     "skus": [{"productId": "app_pro_monthly", "kind": "subscription"},
              {"productId": "app_pro_annual",  "kind": "subscription"}]}
  ]
}'
```

It is created as a **draft** and reaches nobody until started:

```sh
scripts/rh.sh put /api/mobile/paywall '{"appId":"'$APP'","op":"start","experimentId":"'$EXP'"}'
```

**Leave the control's `skus` empty.** At start, the control's list is replaced
by a frozen snapshot of the entitlement defaults. That snapshot is what makes
the comparison honest, and it is why editing the defaults mid-test does not
corrupt a running experiment.

`targetExposures` is optional and advisory: a count to aim for, not a gate.

## The rules that will reject you

Learned by hitting them, not by guessing:

- **2 to 6 variants.** Exactly **one** has `isControl: true`.
- **Weights are whole percentages that sum to exactly 100.** `60 + 50` comes
  back as `Weights must sum to 100 (currently 110)`.
- **Variant keys are short lowercase identifiers.** `monthly_first`, not
  `Monthly First`.
- **Name ≤ 80 chars. `durationDays` is 1 to 180.**
- **At start, every non-control variant needs at least one SKU.** An empty
  non-control variant is a paywall with nothing on it.
- **One live experiment per (app, entitlement)**, enforced at **start**, not
  at create. A second draft is allowed; starting it returns
  `An experiment is already live for this entitlement`. Pause does not release
  the slot; only conclude does.
- **Only drafts can be deleted.** A started experiment returns
  `Only drafts delete` forever after, because its results are history. Conclude
  it instead.

Errors are `{"error": "<sentence>"}` with a 4xx. The sentences are written to
be shown to a human; pass them through rather than rewording them.

## While it runs

- `pause` / `resume`: pause stops new assignments; already-assigned installs
  keep their variant. A paused experiment keeps the same 900s client TTL, so a
  resume propagates as fast as the pause did.
- `updateExperiment` with `weights: {"control": 70, "monthly_first": 30}`
  reweights live. Each reweight opens a new **epoch**, and the sample-ratio
  check runs per epoch. A single all-time chi-square would false-flag every
  reweighted test. Reweighting is normal; it is not cheating.
- `updateExperiment` with `endsAt` extends or shortens the window.

## Read the results

```sh
scripts/rh.sh get "/api/mobile/paywall?appId=$APP&experimentId=$EXP"
```

`results` carries, per variant: `exposures` (the denominator), `startInstalls`,
`paidInstalls`, `paidRate` (a Wilson interval, not a bare percentage),
`trials` / `trialConverted` / `trialConversionPct`, `perSku` starts and paid,
`realizedUsd`, `normalizedMonthlyUsd`, and per-exposure versions of both.

**The headline is `paidInstalls / exposures` with its Wilson interval.** Read
`mode` first: `exposed` means denominators are beacon-confirmed (the app fires
the impression beacon), while `assigned` is the weaker fetch-based fallback, which
over-counts any app that prefetches its paywall config.

Then read `health` before you believe any of it:

- `srm.flagged`: the split is not landing at the configured weights. A
  flagged SRM invalidates the comparison; investigate before concluding.
- `renderIssuePct` per variant: the variant's SKU failed to load on the
  device. A high number is a broken variant, not a losing offer.
- `attribution.coveragePct`: how much revenue is actually linked back. Low
  coverage means the app is not calling `attribute` properly and the money
  numbers are undercounts.
- `environment`: denominators are Production only; Sandbox and Xcode traffic
  is shown so you can see it, not counted.
- `maturingInstalls` / `trialMaturing`: outcomes not yet decided. Never call a
  winner while most of the sample is still maturing.
- `truncated`: the scan hit its cap, so the numbers are a floor.

Report the interval and the health flags. Do not report a winner on
overlapping intervals, and do not report one at all when `srm.flagged` is true.

## Conclude

```sh
scripts/rh.sh put /api/mobile/paywall '{
  "appId":"'$APP'", "op":"conclude", "experimentId":"'$EXP'",
  "winnerKey":"monthly_first", "promote": true
}'
```

`promote: true` copies the winning variant's SKU list into the entitlement
defaults, so every install gets it from then on. `promote: false` ends the test
and leaves the defaults alone. Concluding frees the entitlement's slot for the
next experiment.

## What this skill does not do

- It does not create products. SKUs must already exist in App Store Connect;
  RevenueHog mirrors them, it does not author them.
- It does not set prices. StoreKit is the price authority; an experiment
  changes **which** products are offered and in what order, not what they cost.
- It does not build a paywall. The app owns its UI.
- It does not decide entitlement. `Transaction.currentEntitlements` does.
