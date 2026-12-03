# OpenTelemetry Weaver demonstrator

A local stack that shows what Weaver can do for a shared repository of semantic conventions. The registry in it is an illustration and not an agreed model.

The stack runs on one machine with Docker Desktop. A simulator plays four producers on a device. An OpenTelemetry Collector plays the broker: it accepts all data, keeps all data locally and exports only the registered data. Weaver receives a copy of the stream and compares it with the registry. Prometheus plays the local metric store and evaluates the alert rules that Weaver generates from the limits in the registry.

```mermaid
flowchart LR
    S[stack/simulate.py] -->|OTLP HTTP 4318| C[Collector]
    C -->|everything| L[out/local.jsonl]
    C -->|all metrics| P[Prometheus with generated alert rules]
    C -->|copy, OTLP gRPC| W[Weaver live-check]
    W -->|findings as OTLP logs| C
    C -->|findings only| F[out/findings.jsonl]
    C -->|generated filter: registered only| E[out/export.jsonl]
    R[(registry: OpenTelemetry, organization, product)] --> W
    R -->|weaver registry generate| G[generated/: alert rules, export filter, catalog]
    G --> C
    G --> P
```

Two ways to read the repository without running it: [WALKTHROUGH.md](WALKTHROUGH.md) explains the concepts in seven stops, and [examples/generated/](examples/generated/) shows the files that Weaver generates from the registry.

## Requirements

- Docker Desktop on Windows
- Python 3 (standard library only)
- Windows PowerShell 5.1 or PowerShell 7
- Internet access, because Weaver downloads the OpenTelemetry conventions from GitHub on every run
- Free ports 4317, 4318, 4320, 4321 and 9090

Pinned versions: Weaver v0.28.0, Collector contrib 0.166.0, Prometheus v3.16.0, semantic conventions v1.45.0.

## Quick start

```powershell
.\demo.ps1 all      # runs the main steps in order, about 2 minutes
.\demo.ps1          # lists all steps
.\demo.ps1 down     # stops the stack
```

## The steps and what each one proves

| Step | Goal | What you see |
|---|---|---|
| `check` | One repository with three levels, checks on every change | The organization registry depends on OpenTelemetry, the product registry depends on the organization registry. The organization policy in `organization/policies` requires an owner, an export class, limits and the subsystem. The product policy in `product/policies` requires the product attributes. |
| `generate` | Benefits from the classes without extra work | `generated/prometheus/alerts.yaml`, `generated/collector/export.filter.yaml` and `generated/docs/catalog.md`, all written from the registry. |
| `up` | | Generates the files and starts the Collector, Weaver live-check and Prometheus. |
| `send` | Accept all data on the device | Four producers send data. One conforms, one uses a wrong unit and a legacy label, two send signals that are not registered. |
| `findings` | A reason to register | The findings of Weaver per producer, read from the OTLP logs that Weaver sends back. Each team gets its own list. |
| `report` | | The live-check report: registered and not registered signals, and the registry coverage. |
| `export` | Only registered data leaves the system | Five signals are in the local file, three are in the export file. |
| `alerts` | A parameter with limits gets alert rules | Six rules from two metrics. After `send -Fault` two rules of the supply voltage fire. |
| `infer` | Low entry bar: Weaver drafts a registry from live data | `out/inferred/registry.yaml`. It copies the mistakes of the stream and has no descriptions and no owners. |
| `change` | Checks on every change | The diff and the compatibility check of `product/registry-1.1`. The removed metric and the changed unit block the merge. |
| `emit` | | Weaver sends one conforming example of every registered signal. |
| `package` | Publishing | The manifest and the resolved registry for a `schema_url`. |
| `mcp` | AI agents look up what each name means | `.mcp.json` registers the Weaver MCP server for Claude Code in this folder. |

Two things to try by hand:

- Remove `owner: power-team` in `product/registry-1.0/metrics.yaml` and run `.\demo.ps1 check`. The policy reports `organization_owner_missing` and the exit code is 1.
- Set `export: closed` on a metric, run `.\demo.ps1 generate`, then `docker compose restart collector`, `.\demo.ps1 send` and `.\demo.ps1 export`. The metric no longer reaches the export file.

## Folders

The folders follow the levels. `organization/` and `product/` are what a real conventions repository would contain. `stack/` exists only to run the demonstrator.

```
organization/            level 2, owned by the team that keeps the shared conventions
  registry/              what all products share (device identity, organization.subsystem.name)
  policies/              organization policy in Rego, applies to every product
  templates/registry/    one template target per consumer: prometheus, collector, docs
product/                 level 3, owned by the product team
  registry-1.0/          product specification, version 1.0.0
  registry-1.1/          a proposed change of the product specification, version 1.1.0
  policies/              policy of the product
stack/                   Collector and Prometheus configuration, simulator, summary script
examples/generated/      a copy of the generated files, for readers who do not run anything
.github/workflows/       the checks that run on every pull request
generated/               written by 'demo.ps1 generate', not in the repository
out/                     written by the containers, not in the repository
```

Level 1, the OpenTelemetry semantic conventions, is not in the repository. The manifest of the organization registry names it as a dependency, and Weaver downloads it.

## The Weaver commands behind the steps

`demo.ps1` is a wrapper. These are the commands that it runs, and they work on any system with the Weaver binary or the Docker image. `.\weaver.ps1` runs any of them with the pinned release.

| Step | Command |
|---|---|
| `check` | `weaver registry check -r organization/registry --v2` |
| `check` | `weaver registry check -r product/registry-1.0 --v2 -p organization/policies -p product/policies` |
| `generate` | `weaver registry generate -r product/registry-1.0 --v2 --templates organization/templates <target> generated/<target>`, once for each of `prometheus`, `collector` and `docs` |
| `up` | `weaver registry live-check --registry=product/registry-1.0 --v2 --emit-otlp-logs ...`, see `docker-compose.yaml` |
| `infer` | `weaver registry infer --output=/out/inferred ...`, see `docker-compose.yaml` |
| `change` | `weaver registry diff -r product/registry-1.1 --baseline-registry product/registry-1.0 --v2` |
| `change` | `weaver registry check -r product/registry-1.1 --baseline-registry product/registry-1.0 --v2 -p <compatibility policy of OpenTelemetry>` |
| `emit` | `weaver registry emit -r product/registry-1.0 --v2 --endpoint http://collector:4317` |
| `package` | `weaver registry package -r product/registry-1.0 --v2 -o out/package --resolved-registry-uri <url>` |
| `mcp` | `weaver registry mcp -r product/registry-1.0 --v2` |

## Checks on every change

[.github/workflows/check.yaml](.github/workflows/check.yaml) runs both checks on every pull request. It also generates the outputs and compares them with [examples/generated/](examples/generated/), so the examples cannot go out of date. After a change of the registry or of a template, run `.\demo.ps1 generate` and copy `generated/` to `examples/generated/`.

## What Weaver does not do

- **Weaver is not in the data path.** No Collector component validates against a registry at runtime. The rule "only registered data leaves" is therefore a Collector filter that Weaver generates at build time. Live-check runs next to the stream and reports, and it never blocks data.
- **The export filter works on names only.** The storage metric with the unit `GiBy` and the label `LegacyParam` passes, because its name is registered. A log record without an event name is dropped.
- **Weaver has no class concept.** A class here is a convention: an annotation (`organization_class`), a policy that enforces it and a template that reads it. The natural form, an attribute group of the organization registry that a product metric includes, fails across registries in v0.28.0 (issue 1843, fixed on the main branch).
- **The draft from live data is a list, not a contract.** `registry infer` is experimental and a person must finish its output.
- **The diff does not show changed fields.** The change of the unit from V to mV appears only in the compatibility check, and only because the definition is stable.
- **The names use short prefixes.** The OpenTelemetry naming rules recommend a reverse domain name as the prefix of organization names, for example `com.example.`. The demonstrator uses `organization.` and `product.` to keep the examples short.

## Notes for Windows

- Explorer and `dir` show a size of 0 for the files in `out` while the Collector writes them. The content is there.
- The filter `exclude = ["not_stable"]` in `.weaver.toml` hides these findings in the report but not in the OTLP logs. `stack/summary.py` skips them.
- `demo.ps1` hides the warnings about the upstream OpenTelemetry files. Add `-Raw` to see the full output.
- `.mcp.json` starts the MCP server through `weaver.ps1` with a relative path, so the AI client must start in the root folder of the repository.

## Not verified

- The MCP server with a real AI client. A hand-written JSON-RPC session worked (`initialize`, `tools/list`, `get_metric`).
- Throughput and memory of live-check on a real stream.
- The behavior of the export filter when a condition fails (`error_mode: propagate`).
- Traces. The Collector has a traces pipeline, and the simulator sends no spans.
