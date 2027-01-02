# RevenueHog skills

A Claude Code plugin for [RevenueHog](https://revenuehog.dev). It bundles
four skills, a connector to the RevenueHog MCP and a small
SessionStart hook.

| Skill | What it does |
|---|---|
| `revenuehog-integration` | Adds a RevenueHog SDK to an iOS, React Native or Android app: identify, purchase attribution, paywall products that come from RevenueHog instead of the code, events, the churn survey and in-app feedback. Start here for an app that has never talked to RevenueHog. |
| `revenuehog-paywall` | Finds every place an existing app presents a paywall and moves its hardcoded product lists to products set in the dashboard. |
| `revenuehog-experiments` | Signs a terminal in to the dashboard with a device-flow login and runs paywall A/B tests: variants, weights, start, pause, results and conclude. |
| `revenuehog-insights` | Answers questions about revenue, subscriptions, users and usage (DAU, WAU, MAU), attribution, experiments, reviews, feedback and Apple payouts through the RevenueHog MCP. |

The SDKs themselves live in
[Parra-Inc/revenue-hog-sdks](https://github.com/Parra-Inc/revenue-hog-sdks).

## Install

In Claude Code:

```
/plugin marketplace add Parra-Inc/revenue-hog-skills
/plugin install revenuehog@revenuehog
```

To update an existing install:

```
/plugin marketplace update revenuehog
/reload-plugins
```

**Moving from the old marketplace.** Earlier versions were published from
`Parra-Inc/revenue-hog`. Remove that marketplace and add this one:

```
/plugin marketplace remove revenuehog
/plugin marketplace add Parra-Inc/revenue-hog-skills
/plugin install revenuehog@revenuehog
```

## What else the plugin installs

**MCP connector.** The plugin registers the RevenueHog MCP at
`https://revenuehog.dev/api/mcp`. `revenuehog-insights` queries it, and the
integration and paywall skills save a paywall's products with it. Sign in with
OAuth, or use a `rh_mcp_...` personal access token from Settings, then MCP
tokens in the dashboard. It works in one workspace. About half of its tools can
change something when you ask, such as links, promo codes or the products of a
paywall. None of them changes revenue data.

**SessionStart hook.** When a session opens in a project that has in-app
purchase code (StoreKit, react-native-iap or Play Billing) but no RevenueHog
integration, Claude gets a one-line note that `revenuehog-integration`
applies. It says nothing in any other project. A `.revenuehog-ignore` file at
a project's root turns it off for that project.

## Install without the plugin

Claude Code also finds skills in plain `.claude/skills/` directories. Copying
gets you the skills, but not the MCP connector or the hook.

```sh
git clone https://github.com/Parra-Inc/revenue-hog-skills
mkdir -p ~/.claude/skills
cp -R revenue-hog-skills/skills/revenuehog-* ~/.claude/skills/
```

Use `<your-app>/.claude/skills` instead of `~/.claude/skills` to scope them
to one project. `revenuehog-experiments` needs its `scripts/rh.sh` to sign
in, so copy the whole directory.

## Using them

You rarely need the slash commands. Claude picks a skill up when you say
things like "add RevenueHog to this app", "set up an A/B test for my
paywall", "my product IDs are hardcoded" or "how is my MRR doing". To pick
one yourself:

```
/revenuehog-integration
/revenuehog-paywall
/revenuehog-experiments
/revenuehog-insights
```

No API key is involved. Apps authenticate with App Attest, Play Integrity or by bundle ID,
the experiments terminal signs in with a device flow you approve in a
browser, and the MCP uses OAuth or a personal access token.

## Contributing

Installed copies are cached by version. Any change to a skill, the hook or
the connector must bump the version in both `.claude-plugin/plugin.json` and
`plugins[0].version` in `.claude-plugin/marketplace.json`, in the same
commit. Otherwise `/plugin marketplace update` reports that the latest
version is already installed.

## License

[MIT](LICENSE) © Parra, Inc.
