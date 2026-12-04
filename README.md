# docs-runtime-async-repro

The ["What's new in .NET 11 runtime"](https://learn.microsoft.com/dotnet/core/whats-new/dotnet-11/runtime) page on Learn (source: [`runtime.md`](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/core/whats-new/dotnet-11/runtime.md)) and the CS9328 entries on [Learn](https://learn.microsoft.com/dotnet/csharp/language-reference/compiler-messages/feature-version-errors) (source: [`feature-version-errors.md`](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/csharp/language-reference/compiler-messages/feature-version-errors.md)) make claims about runtime async that .NET SDK 11.0.100 / runtime 11.0.0 contradicts.

## Reproduce

```bash
./legs.sh
```

Needs .NET SDK 11.0.100 (pinned in `global.json`). Takes under a minute.

## Observed vs expected

| Learn says | Observed on 11.0.100 |
|---|---|
| `<UseRuntimeAsync>false</UseRuntimeAsync>` opts a project out ([runtime.md:81](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/core/whats-new/dotnet-11/runtime.md#L81)) | No effect. The method is still compiled as runtime async. The property exists only in dotnet/runtime's own build files. |
| "Pooled methods opt out" ([runtime.md:137](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/core/whats-new/dotnet-11/runtime.md#L137)) | A user method with `[AsyncMethodBuilder(typeof(PoolingAsyncValueTaskMethodBuilder<>))]` is compiled as runtime async. Only the BCL opts its own pooled methods out, by hand ([dotnet/runtime#128943](https://github.com/dotnet/runtime/pull/128943); [dotnet/roslyn#84061](https://github.com/dotnet/roslyn/issues/84061) is open). |
| Libraries "no longer contain compiler-generated state machines" ([runtime.md:73](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/core/whats-new/dotnet-11/runtime.md#L73)) | `Microsoft.NETCore.App` 11.0.0 has 901 runtime-async methods but still 178 `[AsyncStateMachine]` and 114 `[AsyncIteratorStateMachine]` methods in 19 assemblies (linux-x64, CI). Strongest evidence: whole assemblies with 0 runtime-async methods and only state machines, System.Text.Json (17 + 3), System.IO.Pipelines (11), System.Threading.Channels (2 + 1) and System.Linq.AsyncEnumerable (97 + 103). CoreLib's 3 might be hand-opted-out pooled methods, so they prove less. |
| CS9328: "Requires .NET 10+", fixed by upgrading the TargetFramework ([feature-version-errors.md:356](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/csharp/language-reference/compiler-messages/feature-version-errors.md#L356)) | CS9328 is reported only on net10.0 and net11.0 (net9.0 ignores the switch). Fix: remove `__arglist` or declare and apply `[RuntimeAsyncMethodGeneration(false)]` yourself (11.0.0 does not ship it in a public reference assembly; Roslyn matches it by name). The message text on the page ([:237](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/csharp/language-reference/compiler-messages/feature-version-errors.md#L237), [:340](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/csharp/language-reference/compiler-messages/feature-version-errors.md#L340)) also still has the old "currently" wording. |

Versions: .NET SDK 11.0.100, runtime 11.0.0, Roslyn from the SDK, ubuntu-26.04 (image 20261129.15.1).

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
| `fix-cs9328-opt-out-attribute` | fix | a self-declared (not shipped in 11.0.0) `[RuntimeAsyncMethodGeneration(false)]` removes CS9328 |

CI: https://github.com/TheCodeTraveler/docs-runtime-async-repro/actions/runs/47261073150 (green = all 5 bug checks show the problem; control and fix checks are clean)

Upstream issue: https://github.com/dotnet/docs/issues/57110

## Root cause and suggested docs fix

The text was copied from the dotnet/core preview notes, which describe the runtime repo's own build:
- Lines 73 and 81 come from the [preview 4 notes](https://github.com/dotnet/core/blob/5622e486c7f432309d62c2f9c15dcd7e9aca45c6/release-notes/11.0/preview/preview4/runtime.md#L21) (lines 21 and [159](https://github.com/dotnet/core/blob/5622e486c7f432309d62c2f9c15dcd7e9aca45c6/release-notes/11.0/preview/preview4/runtime.md#L159)).
- Line 137 comes from the [preview 6 notes](https://github.com/dotnet/core/blob/5622e486c7f432309d62c2f9c15dcd7e9aca45c6/release-notes/11.0/preview/preview6/runtime.md#L29) (line 29).
- `UseRuntimeAsync` is read only by dotnet/runtime's own build (libraries and tests): [`src/libraries/Directory.Build.targets` L139-L146](https://github.com/dotnet/runtime/blob/deae2e32bf0e018e09d64597b7c59b62b73bb3ce/src/libraries/Directory.Build.targets#L139-L146) (property at L143) and [`eng/testing/tests.targets` L11-L16](https://github.com/dotnet/runtime/blob/deae2e32bf0e018e09d64597b7c59b62b73bb3ce/eng/testing/tests.targets#L11-L16) (property at L14).

- Opt-out: do not set the feature, or append `<Features>$(Features);runtime-async=off</Features>` after an inherited `=on`. Per method: a self-declared `[RuntimeAsyncMethodGeneration(false)]`.
- State machines: say most shared-framework libraries use runtime async and some methods stay classic (out-of-band assemblies, pooled builders, async iterators).
- Pooled methods: say the runtime libraries keep classic async for them because runtime async has no pooling equivalent yet.
- CS9328: update the message text, and move it out of the "upgrade TargetFramework" list.
- Nit not covered here: the bare `<Features>runtime-async=on</Features>` snippet ([runtime.md:67](https://github.com/dotnet/docs/blob/0660550fc6a75f5ab4ebee021dbd4dfae570d987/docs/core/whats-new/dotnet-11/runtime.md#L67)) overwrites inherited features; use `$(Features);runtime-async=on`.
