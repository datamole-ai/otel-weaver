# The demonstrator stack

This folder and the scripts in the root folder run the demonstrator. Nothing here would be part of a real conventions repository.

| File | Role |
|---|---|
| [collector/otelcol.yaml](collector/otelcol.yaml) | The Collector, which plays the broker on the device |
| [prometheus/prometheus.yml](prometheus/prometheus.yml) | The local metric store, which evaluates the generated alert rules |
| [simulate.py](simulate.py) | Four simulated producers |
| [summary.py](summary.py) | Short summaries of the output files |
| [../docker-compose.yaml](../docker-compose.yaml) | The containers: Collector, Weaver live-check, Prometheus |
| [../demo.ps1](../demo.ps1) | The steps of the demonstrator |
| [../weaver.ps1](../weaver.ps1) | Runs any Weaver command with the pinned release in Docker |

## Requirements

- Docker Desktop on Windows
- Python 3 (standard library only)
- Windows PowerShell 5.1 or PowerShell 7
- Internet access, because Weaver downloads the OpenTelemetry conventions from GitHub on every run
- Free ports 4317, 4318, 4320, 4321 and 9090

Pinned versions: Weaver v0.28.0, Collector contrib 0.166.0, Prometheus v3.16.0, semantic conventions v1.45.0.

## The steps

Run a step with `.\demo.ps1 <step>` from the root folder. `.\demo.ps1 all` runs the main steps in order.

| Step | What you see |
|---|---|
| `check` | Both registries pass. The product is checked with the organization policy and the product policy. |
| `generate` | The alert rules, the export filter and the catalog, written to `generated/`. |
| `up` | Generates the files and starts the Collector, Weaver live-check and Prometheus. |
| `send` | Four producers send data. One conforms, one uses a wrong unit and a legacy label, two send signals that are not registered. With `-Fault` the supply voltage is below its limits. |
| `findings` | The findings of Weaver per producer, read from the OTLP logs that Weaver sends back. |
| `report` | The live-check report: registered and not registered signals, and the registry coverage. |
| `export` | Five signals are in the local file, three are in the export file. |
| `alerts` | Six rules from two metrics. After `send -Fault` two rules of the supply voltage fire. |
| `infer` | Weaver drafts a registry from the live stream, in `out/inferred/registry.yaml`. |
| `change` | The diff and the compatibility check of `product/registry-1.1`. The removed metric and the changed unit block the merge. |
| `emit` | Weaver sends one conforming example of every registered signal. |
| `package` | The manifest and the resolved registry for a `schema_url`. |
| `mcp` | How to use the Weaver MCP server. `.mcp.json` registers it for Claude Code. |
| `down`, `clean` | Stops the stack. `clean` also removes `generated/` and `out/`. |

Two things to try by hand:

- Remove `owner: power-team` in `product/registry-1.0/metrics.yaml` and run `.\demo.ps1 check`. The policy reports `organization_owner_missing` and the exit code is 1.
- Set `export: closed` on a metric, run `.\demo.ps1 generate`, then `docker compose restart collector`, `.\demo.ps1 send` and `.\demo.ps1 export`. The metric no longer reaches the export file.

## The Weaver commands behind the steps

`demo.ps1` is a wrapper. These are the commands that it runs, and they work on any system with the Weaver binary or the Docker image.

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

## The four producers

| Producer | What it sends | What live-check reports |
|---|---|---|
| Power | The supply voltage exactly as registered | Nothing |
| Storage | The registered storage metric, with the unit `GiBy` and the old label `Sensor` in place of `product.sensor.id` | Wrong unit, unknown attribute, required attribute missing |
| Thermal | A metric with the old name `legacy_temp_1` | Metric not registered, attribute not registered |
| Controller | The registered event with the severity "Fatal", and the event `app.job.started` | Value not in the list (for information only), event not registered |

## The pipeline

[../.github/workflows/check.yaml](../.github/workflows/check.yaml) runs both checks on every pull request. It also generates the outputs and compares them with [../examples/generated/](../examples/generated/), so the examples cannot go out of date. After a change of the registry or of a template, run `.\demo.ps1 generate` and copy `generated/` to `examples/generated/`.

The workflow does not run the compatibility check, because `product/registry-1.1` fails it on purpose. A real pipeline would add this command for every pull request, with the last published version as the baseline: `weaver registry check -r <registry> --baseline-registry <baseline> --v2 -p <compatibility policy>`.

## Notes

- Explorer and `dir` show a size of 0 for the files in `out` while the Collector writes them. The content is there.
- The filter `exclude = ["not_stable"]` in `.weaver.toml` hides these findings in the report but not in the OTLP logs. `summary.py` skips them.
- `demo.ps1` hides the warnings about the upstream OpenTelemetry files. Add `-Raw` to see the full output.
- The steps `check`, `generate` and `change` return the exit code of Weaver, so `change` ends with 1 on purpose.
- The compatibility policy in `demo.ps1` comes from the main branch of `opentelemetry-weaver-packages` and is not pinned. The result of the `change` step can change when that policy changes.
- `.mcp.json` starts the MCP server through `weaver.ps1` with a relative path, so the AI client must start in the root folder of the repository.

## Not verified

- The MCP server with a real AI client. A hand-written JSON-RPC session worked (`initialize`, `tools/list`, `get_metric`).
- The pipeline on GitHub. Its commands are the same as in the local run.
- The throughput and memory of live-check on a real stream.
- The behavior of the export filter when a condition fails (`error_mode: propagate`).
- Traces. The Collector has a traces pipeline, and the simulator sends no spans.
- One finding of live-check. A registered attribute that is sent on a metric that is not registered was reported as "does not exist in the registry". The cause is not investigated, and the simulator avoids the case.
