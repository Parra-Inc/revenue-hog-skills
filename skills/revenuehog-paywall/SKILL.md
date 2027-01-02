---
name: revenuehog-paywall
description: 'Audit an existing app for every place a paywall is presented and rewire those call sites to server-driven RevenueHog SKUs, so the offer set and its order are dashboard-editable and A/B testable without an app update. Finds hardcoded product id lists across Swift/StoreKit 2, React Native and Android/Play Billing, converts each to a paywall fetch with a compiled-in fallback, adds the impression beacon, and registers the entitlement defaults. Use when the user says "/revenuehog-paywall", "make my paywall server-driven", "find where my paywalls are", "my product ids are hardcoded", "I want to A/B test my paywall offers", or has an app already using RevenueHog and wants the offer set moved to the dashboard.'
user_invocable: true
model: opus
---

# Move an app's paywall offers to the server

The job: find every place this app decides *which products to show*, and
replace that decision with a RevenueHog fetch, without changing the paywall's
look, its purchase flow, or who it thinks is entitled.

Related: [[revenuehog-integration]] does first-time SDK setup (do that first if
`configure()` is nowhere in the project). [[revenuehog-experiments]] is the
dashboard side that then runs the tests.

## What actually changes

Only the product id list, and its order. Explicitly NOT changed:

- **The UI.** The app keeps its own paywall design.
- **Prices.** StoreKit and Play Billing remain the price authority. RevenueHog
  never sends a price; sending one would be a lie the moment a storefront
  differs.
- **Entitlement.** `Transaction.currentEntitlements` (or the app's existing
  check) still decides whether someone is subscribed, and therefore whether a
  paywall shows at all. RevenueHog decides what is *on* it, not *who sees* it.
- **The purchase call.** Buying is untouched.

## Step 1: find the call sites

Do not trust one search. Product ids leak into more places than the paywall
screen, and the ones you miss are the ones that keep serving a stale offer.

```sh
# The product ids themselves: usually a reverse-DNS or snake_case family.
rg -n 'com\.[a-z0-9]+\.[a-z0-9_.]*(monthly|annual|yearly|weekly|lifetime|pro|plus|premium)' --hidden
rg -n '"[a-z0-9_]+_(monthly|annual|yearly|weekly|lifetime)"'

# The APIs that take them.
rg -n 'Product\.products\(for:|StoreKit|SKProductsRequest'          # Swift
rg -n 'getSubscriptions|getProducts|requestSubscription|react-native-iap|expo-in-app-purchases'
rg -n 'queryProductDetailsAsync|QueryProductDetailsParams|BillingClient'  # Android

# Where a paywall gets presented (the surface, not the products).
rg -n -i 'paywall|upsell|subscribe(View|Screen|Sheet)|PurchaseScreen|showPaywall'

# Third-party paywall layers that may already own the offer set.
rg -n 'RevenueCat|Purchases\.shared|getOfferings|Superwall|Adapty|Glassfx'
```

Then read each hit and classify it: **a presentation site** (a paywall is about
to appear), **a product-loading site** (ids to StoreKit), or **a mention** (an
analytics string, a test fixture, a comment). Only the first two get rewired.

Report the list to the user before editing anything. An app usually has more
paywalls than its developer remembers: onboarding, a settings upsell, a
feature-gate sheet, a win-back prompt. Each is a separate call site, and they
may deserve different entitlements.

## Step 2: decide the entitlement keys

One entitlement per *offer set*, not per paywall. If onboarding and the
settings upsell sell the same thing, they share `pro` and can be tested
together. If a feature-gate sheet sells a different tier, that is its own key.

Names are short lowercase identifiers: `pro`, `plus`, `credits`. Look first at
what exists (`rh_paywall` of the RevenueHog MCP, or
`scripts/rh.sh get "/api/mobile/paywall?appId=$APP"`) and use a key that is
there. Otherwise take the name the code already has for the tier, and confirm a
new one with the user: it can't be changed later.

## Step 3: register the current lists as defaults

Before changing any code, put the app's **existing** ids into RevenueHog as
that entitlement's defaults, in the order the app renders them today. Then the
first fetch returns exactly what the app already shows, and the rewire is a
provable no-op.

**Take the order from what the screen draws, not from the constant.** A paywall
often has annual on top while `allProductIDs` starts with monthly. Read the view,
or open the paywall and look.

With the RevenueHog MCP connected:

```
rh_paywall_upsert {
  "app": "<bundle ID>", "entitlement": "pro",
  "products": [{ "productId": "app_pro_annual" }, { "productId": "app_pro_monthly" }]
}
```

It takes the `kind` from the store's catalog and asks for it when the catalog
doesn't know a product. A list that exists is live in the app: it is replaced
only with `confirm: true`, after the user has seen both. iOS and Android are two
apps with their own lists, and the same bundle ID means the iOS app, so pass the
app's ID for Android.

Without the MCP, use the experiments skill's helper:

```sh
scripts/rh.sh put /api/mobile/paywall '{
  "appId": "'$APP'", "op": "upsertEntitlement", "key": "pro",
  "skus": [{"productId": "app_pro_annual",  "kind": "subscription"},
           {"productId": "app_pro_monthly", "kind": "subscription"}]
}'
```

Use `kind: "iap"` for consumables and non-consumables, `"subscription"` for
auto-renewables. Getting this wrong does not break serving, but it makes the
dashboard lie about what the app sells.

## Step 4: rewire each call site

**Swift (StoreKit 2).** The fallback is a required argument on purpose:

```swift
// Before
let ids = ["app_pro_annual", "app_pro_monthly"]
let products = try await Product.products(for: ids)

// After
let paywall = await RevenueHog.paywall(
    for: "pro",
    fallback: ["app_pro_annual", "app_pro_monthly"]   // the ids that were hardcoded
)
let products = try await paywall.products()           // loads AND re-sorts to server order
// ...once the paywall is actually on screen:
RevenueHog.paywallShown(paywall, rendered: products.map(\.id))
```

**React Native.**

```ts
const paywall = await RevenueHog.paywall('pro', ['app_pro_annual', 'app_pro_monthly']);
const products = await getSubscriptions({ skus: paywall.productIds });
const ordered = paywall.productIds
  .map((id) => products.find((p) => p.productId === id))
  .filter(Boolean);
// after render:
RevenueHog.paywallShown(paywall, ordered.map((p) => p.productId));
```

**Android (Kotlin).** `paywall` is callback-based; hop to the main thread
before touching views:

```kotlin
RevenueHog.paywall("pro", listOf("app_pro_annual", "app_pro_monthly")) { paywall ->
    // query Play Billing with paywall.productIds, re-sort to that order, render
    // then: RevenueHog.paywallShown(paywall, renderedIds)
}
```

The SDK handles the install id, the cache and its TTL, serving stale on
failure, and reporting the StoreKit environment. Do not reimplement any of
that. Only reach for raw `POST /api/sdk/v1/paywall` when the app cannot take
the SDK at all, and then read the rules in [[revenuehog-integration]] first.

## The rules that make or break it

- **Hold the plans' places until the answer is there.** It can take up to 2.5
  seconds. Drawing the fallback first and the answer second makes plans change
  places under somebody's finger. Show placeholders of the same size, load
  prices at the same time, and keep the buy button waiting.
- **Plans with a design of their own are matched by ID.** When the code has one
  tile for annual and one for monthly, map each returned ID to its tile, in the
  returned order. Leave out an ID this version can't draw, drop repeats, and
  use the fallback when none is left. Check what else assumes that all plans are
  there: the one selected at first, a "best value" badge that compares two
  plans, a text that names the annual price.
- **The app's own off switches still count.** An app that turns RevenueHog off
  for children, in UI tests or for screenshots shows its built-in list there,
  without asking.
- **Every call site keeps a compiled-in fallback list**, and it must be the
  real current ids, not a placeholder. The paywall is the money path; an empty
  response, a timeout, or a user in an airport lounge must still see something
  to buy.
- **Render in the returned order.** `Product.products(for:)` and
  `queryProductDetailsAsync` both return products unordered. Re-sort, always.
  Order is frequently the entire experiment.
- **Fetch when the paywall is about to show**, not at launch. A launch prefetch
  assigns a variant to a user who may never see a paywall, which quietly
  inflates every denominator.
- **Fire `paywallShown` after products load, once per appearance.** Fetch
  assigns, the beacon exposes. Without it, results fall back to the weaker
  `assigned` mode and a variant whose SKU failed to load reads as a losing
  offer instead of a broken one.
- **Pass the rendered ids**, not the requested ids. The difference is exactly
  what detects a SKU that failed to load in some storefront.
- **Keep calling `attribute` on purchase.** An experiment with no attributed
  revenue has nothing to compare.
- **Do not gate anything on the response.** If it comes back empty, render the
  fallback. Never show an error, never show an empty paywall, never block.

## If the app already uses RevenueCat, Superwall or Adapty

Those layers already own the offer set through their own remote config. Do not
drive the same paywall from both: pick one owner per entitlement and say so out
loud to the user. RevenueHog is the right owner when they want the offer set
tested against real attributed revenue; the other tool is the right owner when
it is also rendering the paywall UI. A reasonable middle ground is to leave
existing paywalls alone and wire only new ones.

## Step 5: verify before calling it done

1. **Build it.** Do not report success on an edit you did not compile.
2. **Run it and open every paywall you touched.** Confirm the same products
   appear in the same order as before the change (they must, because step 3
   seeded the defaults with exactly those ids).
3. **Confirm the server saw it.** After opening a paywall, the dashboard's
   entitlement should show recent activity, and once an experiment is running,
   `exposed` counts should climb only when a paywall actually appeared.
4. **Test the fallback deliberately.** Airplane mode, open the paywall: the
   compiled-in list must still render. This is the check people skip and the
   one that matters.
5. **QA a variant without polluting results** with `forceVariant: "<key>"` on a
   non-Production build. The server honors it only for Sandbox/Xcode
   environments and records nothing.

Then commit, one call site family per commit if the app has several.
