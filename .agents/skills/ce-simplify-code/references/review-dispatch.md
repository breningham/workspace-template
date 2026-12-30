# Review dispatch

Read when the invocation selects a provider/model or native dispatch cannot inherit the current settings. Provider and model choices affect only the review child; the main thread applies changes and verifies them.

## Invocation

These are skill arguments interpreted by the agent, not shell commands:

```text
/ce-simplify-code
/ce-simplify-code src/orders --provider codex --model <available-model-id>
/ce-simplify-code --model <current-provider-model-id>
/ce-simplify-code review this branch using Gemini through Antigravity
```

With no selection, use the current provider/model and effort. With only a model, keep the current provider. With only a provider, keep the current model if that provider is current; otherwise use its exposed configured default or ask for a model. Resolve ambiguous names against available capabilities; do not guess a provider, model, or effort mapping.

## T3 Code

Use native dispatch for a same-provider child with inherited settings when supported. Use `delegate_task` for another provider or user-requested model/effort settings. Call `orchestrator_capabilities` once per thread before the first delegation, then again only after an error or a user-named provider change. Discover late-loaded tools before declaring them unavailable.

Resolve the user's choice to an enabled provider and a supported model. Put provider-specific settings in `target.options` using the exposed schema. Pass the compact handoff and all three rubrics as one report-only task in the existing checkout. A subagent request does not authorize a new top-level thread or a separate worktree.

Follow the running delegate's returned `next` instructions. If a later review is requested, create a new `delegate_task` with the previous report, dispositions, and new diff; do not restart the entire investigation or send a re-check through thread messaging. Cancel a delegate that is replaced or no longer needed.

## Other hosts and unavailable selections

For a supported same-provider override, use the native model selector rather than putting the model name only in the prompt. For cross-provider work, use an available supported delegation tool.

If the requested provider/model cannot run, report the specific limitation and ask the user to choose an available alternative. Do not silently inherit, switch provider, launch a CLI workaround, or replace the requested review with an inline pass.
