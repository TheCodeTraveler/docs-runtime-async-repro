# docs-runtime-async-repro

The "What's new in .NET 11 runtime" page on Learn (`docs/core/whats-new/dotnet-11/runtime.md`) and the CS9328 entry in `feature-version-errors.md` make claims about runtime async that .NET SDK 11.0.100 / runtime 11.0.0 contradicts.

## Reproduce

```bash
./legs.sh
```

Needs .NET SDK 11.0.100 (pinned in `global.json`). Takes under a minute.

## Observed vs expected

| Learn says | Observed on 11.0.100 |
|---|---|
| `<UseRuntimeAsync>false</UseRuntimeAsync>` opts a project out | No effect. The method is still compiled as runtime async. The property exists only in dotnet/runtime's own build files. |
| "Pooled methods opt out" | A user method with `[AsyncMethodBuilder(typeof(PoolingAsyncValueTaskMethodBuilder<>))]` is compiled as runtime async. Only the BCL opts its own pooled methods out, by hand ([dotnet/runtime#128943](https://github.com/dotnet/runtime/pull/128943); [dotnet/roslyn#84061](https://github.com/dotnet/roslyn/issues/84061) is open). |
| Libraries "no longer contain compiler-generated state machines" | `Microsoft.NETCore.App` 11.0.0 still has 177 `[AsyncStateMachine]` and 114 `[AsyncIteratorStateMachine]` methods in 19 assemblies (CoreLib, System.Net.Http, System.Text.Json, ...). |
| CS9328: "Requires .NET 10+", fixed by upgrading the TargetFramework | CS9328 is reported only on net10.0 and net11.0 (net9.0 ignores the switch). Fix: remove `__arglist` or add `[RuntimeAsyncMethodGeneration(false)]`. The message text on the page also still has the old "currently" wording. |

Versions: .NET SDK 11.0.100, runtime 11.0.0, Roslyn from the SDK, ubuntu-latest.

## Legs

`legs.sh` runs every leg. A bug leg passes when the bug shows. A control or fix leg passes when it is clean. A leg fails if its app did not print `Results: 1 2`, its build failed or its marker is missing, so nothing passes vacuously. The workflow is green only when all legs pass, and its job summary lists expected vs observed per leg.

| Leg | Kind | Proves |
|---|---|---|
| `bug-opt-out-property-is-noop` | bug | `runtime-async=on` plus `UseRuntimeAsync=false` still gives `implFlags=Async` |
| `bug-pooled-method-not-opted-out` | bug | pooled-builder method gives `implFlags=Async` |
| `bug-bcl-still-has-state-machines` | bug | CoreLib, System.Net.Http and System.Text.Json still have `[AsyncStateMachine]` |
| `bug-cs9328-net10`, `bug-cs9328-net11` | bug | `__arglist` in an async method reports CS9328 on .NET 10 and 11 |
| `control-switch-off`, `control-switch-off-pooled` | control | same code without the switch is classic (`implFlags=IL`) |
| `control-scanner-tells-modes-apart` | control | the metadata scanner sees runtime async only with the switch on |
| `control-cs9328-net9` | control | net9.0 builds clean |
| `fix-append-runtime-async-off` | fix | `$(Features);runtime-async=on` then `$(Features);runtime-async=off` is classic (last value wins) |
| `fix-cs9328-opt-out-attribute` | fix | a self-declared `[RuntimeAsyncMethodGeneration(false)]` removes CS9328 |

CI: (run link added after the first run)

Upstream issue: (to be filed)

## Root cause and suggested docs fix

The text was copied from the dotnet/core preview notes, which describe the runtime repo's own build.

- Opt-out: do not set the feature, or append `<Features>$(Features);runtime-async=off</Features>` after an inherited `=on`. Per method: `[RuntimeAsyncMethodGeneration(false)]`.
- State machines: say most shared-framework libraries use runtime async and some methods stay classic (out-of-band assemblies, pooled builders, async iterators).
- Pooled methods: say the runtime libraries keep classic async for them because runtime async has no pooling equivalent yet.
- CS9328: update the message text, and move it out of the "upgrade TargetFramework" list.
- Nit not covered here: the bare `<Features>runtime-async=on</Features>` snippet overwrites inherited features; use `$(Features);runtime-async=on`.
