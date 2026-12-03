# Walkthrough of the Weaver demonstrator

This guide leads you through the demonstrator in seven stops. Each stop explains one concept of OpenTelemetry Weaver, names the files to open and gives a few things to try. The whole walk takes about 45 minutes.

See [README.md](README.md) for the requirements and for the list of all steps of `demo.ps1`.

## Before you start

Weaver is a command line tool. It works on a registry, which is a set of YAML files that define metrics, events and attributes. Weaver has five jobs:

- It resolves a registry and its dependencies into one complete model.
- It checks the model against rules.
- It generates files from the model with templates.
- It compares a live stream of telemetry with the model.
- It compares two versions of the model.

Weaver is a tool for build time and test time. It is not a component of the data path. On the device, the OpenTelemetry Collector moves and filters the data.

All commands below run from the root folder of the demonstrator. `.\demo.ps1` runs the prepared steps, and `.\weaver.ps1` runs any Weaver command with the pinned release in Docker.

## Stop 1: the registry and its three levels

**Concept.** A registry can depend on another registry. A definition can then use a name from the other registry with the key word `ref`, and it does not repeat the definition. This is how one shared repository gets its levels.

The demonstrator has three levels:

| Level | Folder | Content |
|---|---|---|
| 1 | OpenTelemetry semantic conventions v1.45.0 (downloaded) | Standard names such as `service.name` and `device.id` |
| 2 | [organization/registry/](organization/registry/) | What all products share: the device identity and `organization.subsystem.name` |
| 3 | [product/registry-1.0/](product/registry-1.0/) | The specification of one product |

Each level has a `manifest.yaml` that gives its `schema_url` and its dependency on the level above.

**Placement rule.** A name belongs to the lowest level that all its users share. `product.group.name` is a concept of one product, so the product registry defines it. `organization.subsystem.name` is common to all products, so the organization registry defines it.

**Files to open.**

- [organization/registry/common.yaml](organization/registry/common.yaml): the shared attribute and the two shared classes.
- [product/registry-1.0/attributes.yaml](product/registry-1.0/attributes.yaml): the attributes that the product defines.
- [product/registry-1.0/metrics.yaml](product/registry-1.0/metrics.yaml): two metrics. In the attribute list of the first metric (lines 15 to 20), `ref: product.group.name` points to the product registry and `ref: organization.subsystem.name` points one level up. The syntax is the same.
- [product/registry-1.0/events.yaml](product/registry-1.0/events.yaml): one event.
- [product/registry-1.0/resource.yaml](product/registry-1.0/resource.yaml): the identity that every producer must send.

**Try it.**

1. Run `.\demo.ps1 check`. Both registries pass.
2. Make a typo in one `ref` in `product/registry-1.0/metrics.yaml` and run it again. Weaver reports that the reference does not resolve. Fix the typo.

## Stop 2: the policy

**Concept.** `registry check` does two things. First, Weaver checks the form: the files are valid and every `ref` resolves. Second, it runs your own rules, which are called policies. Everything that is specific to the organization belongs in a policy.

**Annotations.** The block `annotations` of a metric or event is free text for Weaver. The owner, the export class, the limits and the class (`organization_class`) live there. Only the policies and the templates give them a meaning.

**How to read a rule.** The policies are written in Rego, the language of Open Policy Agent:

```rego
deny contains organization_finding("organization_owner_missing", ...) if {
    some s in array.concat(input.registry.metrics, input.registry.events)
    not s.annotations.owner
}
```

Read it as: "for some signal `s` among the metrics and events, if `s` has no owner, add a finding". All lines of the body must hold. `some s in ...` tries every signal, so one rule gives one finding per signal that breaks it. The line `package after_resolution` at the top of the file means that the rule sees the resolved registry, with every `ref` replaced by its full definition.

**Two layers.** The check runs with `-p organization/policies -p product/policies`, and Weaver combines both folders.

- [organization/policies/organization.rego](organization/policies/organization.rego) is the organization policy. It requires an owner, a valid export class, limits for a parameter with limits, and the subsystem for every parameter. It knows only the names of the organization registry.
- [product/policies/product.rego](product/policies/product.rego) is the product policy. It requires the group name and the parameter name on every `product.*` metric.

In a real repository the organization policy lives once, next to the organization registry. A product adds a policy only if it has rules of its own. Three details matter:

- A product policy can only add rules. This holds only if the shared pipeline owns the check command, so that a product cannot drop the organization policy.
- All policies share one namespace. Give the helpers and the finding ids a prefix per team (`organization_`, `product_`).
- The organization policy must not mention product names.

**Try it.**

1. Delete `owner: power-team` in [product/registry-1.0/metrics.yaml](product/registry-1.0/metrics.yaml) and run `.\demo.ps1 check`. You get `organization_owner_missing` and exit code 1.
2. Put the line back, delete the `ref` to `product.parameter.name` in one metric, and run the check again. You get `product_attribute_missing`.
3. Restore the file.

The exit code is the whole mechanism of "checks on every change". The pipeline runs this command and blocks the merge when the code is not 0.

## Stop 3: the generated files

**Concept.** `registry generate` is a template engine on top of the resolved registry. Weaver hands the model to a set of Jinja templates and writes one file per template. Weaver does not know what an alert rule or a Collector filter is. All of that knowledge is in the templates.

The command behind `.\demo.ps1 generate` is:

```powershell
.\weaver.ps1 registry generate -r product/registry-1.0 --v2 --templates organization/templates prometheus generated/prometheus
```

`prometheus` is the target, which is the folder [organization/templates/registry/prometheus/](organization/templates/registry/prometheus/), and `generated/prometheus` is the output folder. There is one target per tool that consumes the output: `prometheus`, `collector` and `docs`. The step runs the command once for each.

**The three outputs.**

| File | Template | Purpose |
|---|---|---|
| `generated/prometheus/alerts.yaml` | [alerts.yaml.j2](organization/templates/registry/prometheus/alerts.yaml.j2) | Alert rules for Prometheus, one per limit in the registry. The owner becomes a label of the alert. |
| `generated/collector/export.filter.yaml` | [export.filter.yaml.j2](organization/templates/registry/collector/export.filter.yaml.j2) | A Collector processor that drops every metric and event whose name is not registered with an export class. |
| `generated/docs/catalog.md` | [catalog.md.j2](organization/templates/registry/docs/catalog.md.j2) | The documentation for people. |

Each target folder has a `weaver.yaml` that lists its templates and the names of the output files. The templates belong to the organization level, so every product gets the same outputs. [examples/generated/](examples/generated/) holds a copy of the three outputs for readers who do not run the demonstrator.

**Try it.**

1. Run `.\demo.ps1 generate` and open the three files in `generated/`.
2. Compare `generated/prometheus/alerts.yaml` with the limits in [product/registry-1.0/metrics.yaml](product/registry-1.0/metrics.yaml). The supply voltage has two levels with a minimum and a maximum, which gives four rules. The used storage has two levels with a maximum only, which gives two rules.
3. Change one limit, generate again and see the rule change. Set it back.

**What to notice.**

- The policy protects the template. The template reads the owner without a check, and this is safe only because the policy stops a registry without an owner.
- A class is this combination: an annotation, a policy that enforces it and a template that reads it. A product team sets `organization_class: parameter_with_limits`, and the organization templates do the rest.
- Generated files are build output. Nobody edits them, and they are not in the repository.

## Stop 4: the live stream and live-check

**Concept.** `registry live-check` compares real telemetry with the registry and writes a finding for each difference. It only reports. It gets a copy of the stream, and it never stops or changes data.

**How a command line tool receives a stream.** The command does not exit. It starts a server inside the process and listens on two ports:

- Port 4317 accepts OTLP over gRPC. For the Collector, Weaver looks like any other OTLP backend.
- Port 4320 is the admin port. It serves `/health`, `/stop`, `/report` and `/shutdown` over HTTP. The report is JSON. Weaver has no web page.

Live-check can also read recorded telemetry from a file or from standard input and then exit. In a test pipeline it runs only for the length of the integration tests, and this is the form to recommend to product teams.

**The setup.** [docker-compose.yaml](docker-compose.yaml) runs three containers:

- The simulator [stack/simulate.py](stack/simulate.py) plays four producers and sends to the Collector.
- The Collector plays the broker. It sends a copy of everything to Weaver ([stack/collector/otelcol.yaml](stack/collector/otelcol.yaml), exporter `otlp/weaver`).
- Weaver runs live-check against `product/registry-1.0`.

Weaver returns the findings in two ways. The report on port 4320 is a summary of one session. With the option `--emit-otlp-logs`, Weaver also sends every finding as an OTLP log record back to the Collector, which writes them to `out/findings.jsonl`.

**The four producers.**

| Producer | What it sends | What live-check says |
|---|---|---|
| Power | The supply voltage exactly as registered | Nothing |
| Storage | The registered storage metric, with the unit `GiBy`, the legacy label `LegacyParam` and no parameter name | Wrong unit, unknown attribute, required attribute missing |
| Thermal | The old name `legacy_temp_1`, and `product.group.name` as a number | Metric not registered, wrong type |
| Controller | The registered event with the severity "Fatal", and the event `app.job.started` | Value not in the enum, event not registered |

**Try it.**

1. `.\demo.ps1 up` starts the stack.
2. `.\demo.ps1 send` sends a few rounds.
3. `.\demo.ps1 findings` shows the findings per producer.
4. `.\demo.ps1 report` stops the session, downloads the report to `out/report.json`, prints a summary and starts Weaver again.

**What to notice.**

- The findings per producer are the reason for a team to register its data. Each team gets its own list of what to fix.
- [.weaver.toml](.weaver.toml) tells live-check to compare every resource with the group `product.resource`. A producer without `device.id` would get a finding.
- Live-check in v0.28.0 accepts only OTLP over gRPC, without TLS and without compression.

## Stop 5: the export rule and the alerts

### The export rule

**Concept.** The Collector has two kinds of pipelines over the same input. The local pipelines have no filter, so everything is accepted and kept in `out/local.jsonl`. The export pipelines pass the data through the generated processor `filter/registered_only`, and write to `out/export.jsonl`. That file stands for the destination outside the device.

The Collector starts with two configuration files and merges them. [stack/collector/otelcol.yaml](stack/collector/otelcol.yaml) is written by hand and names the processor. `generated/collector/export.filter.yaml` defines it.

**Try it.**

1. Run `.\demo.ps1 export`. Five signals are in the local file and three are in the export file.
2. The two missing signals are `legacy_temp_1` and `app.job.started`, which nobody registered.
3. The metric of the storage producer is in the export, with its wrong unit and its legacy label. The filter looks only at the name.
4. Optional: set `export: closed` on the storage metric. Run `.\demo.ps1 generate`, `docker compose restart collector`, `.\demo.ps1 send` and `.\demo.ps1 export`. The metric no longer leaves, and it is still in the local file. Set it back and repeat the generate and restart steps.

**What to notice.**

- Weaver wrote the filter at build time, and the Collector enforces it alone. A new registration reaches the device only when the new file is delivered and the Collector restarts.
- The template uses the export class only as yes or no. A real setup with several destinations would generate one filter per destination.

### The alerts

**Concept.** The Collector also sends all metrics to Prometheus, which evaluates the six generated rules. Prometheus replaces the dots of the names with underscores, so the rules use names such as `product_power_supply_voltage`.

**Try it.**

1. Run `.\demo.ps1 alerts`. Six rules are loaded and none fires.
2. Run `.\demo.ps1 send -Fault`. The power producer now sends about 2.5 V.
3. Run `.\demo.ps1 alerts` again, or open http://localhost:9090/alerts. The warning rule (below 2.9) and the critical rule (below 2.7) fire.
4. Run `.\demo.ps1 send` to return to normal values.

**What to notice.**

- The power team wrote only the limits in the registry. Nobody wrote an alert rule by hand.
- The rules work on all data, and not only on exported data. Prometheus sits before the export filter.
- The storage rules never fire here. The storage producer sends values in `GiBy` and the limits are in bytes, and a rule does not know the unit. Live-check found this mistake in stop 4, which shows why the two tools belong together.
- Prometheus only decides that an alert fires. Sending it to a person is the job of Alertmanager, which the demonstrator does not run.

## Stop 6: a change of the registry

**Concept.** A registry is a contract, because dashboards, alert rules and the export filter depend on its names and units. Weaver compares a new version with the old one, which is called the baseline, in two ways:

- `registry diff` describes the change for the reviewer.
- `registry check` with `--baseline-registry` judges the change. It fails when the change breaks compatibility.

**The setup.** [product/registry-1.1/](product/registry-1.1/) is the proposed version 1.1.0 of the product registry and plays the role of a pull request. It changes the unit of the supply voltage from V to mV, removes the storage metric and adds the metric `product.enclosure.temperature`. The second folder exists only because the demonstrator is not a git repository. In a real repository the baseline is the last published version.

**Try it.**

Run `.\demo.ps1 change`. The diff lists one added and one removed metric. The compatibility check then fails with exit code 1 and two violations: `compatibility_metric_missing` for the removed metric, and `compatibility_metric_changed_unit` for the supply voltage.

**What to notice.**

- The compatibility policy comes from the OpenTelemetry project. The script passes a git URL to `-p`, and Weaver downloads it. You do not write the rules for "what is a breaking change" yourself.
- Stability decides how strict the check is. The definitions of version 1.0 are stable, so a change of the unit is a violation. For a definition with `stability: development` the same change is allowed. A removed metric is a violation in both cases.
- The diff of v0.28.0 does not show changed fields. A reviewer who reads only the diff would miss the change from V to mV.
- Stability supports the low entry bar. A team registers its data as `development` and can still change it. When consumers depend on a metric, the team sets it to `stable`, and the pipeline then protects the consumers. The new metric of version 1.1 shows this: it enters as `development`.
- To retire a metric, mark it as deprecated in the registry and keep the definition. Do not delete it.

`.\demo.ps1 package` shows the publishing side. It writes the resolved registry and a manifest for the `schema_url`.

## Stop 7: the draft from live data and the MCP server

### The draft from live data

**Concept.** `registry infer` is the reverse of live-check. It receives a stream and writes a registry file that describes what it saw. A team with telemetry and no registry gets a first draft in a minute. The command is experimental in v0.28.0.

**Try it.** Run `.\demo.ps1 infer`. The script swaps the live-check container for an infer container, sends two rounds and prints `out/inferred/registry.yaml`.

**What to notice.**

- The draft copies the mistakes of the stream: the unit `GiBy`, the attribute `LegacyParam` and the old temperature name.
- The draft has no descriptions, owners, export classes, limits or classes. Those parts give the benefits of stops 3 and 5.
- The draft is one flat file. A person decides what is a reference to the organization registry.

The draft removes the typing, and it does not remove the thinking. The conversion of an existing model is not a Weaver feature. It would be a script of your own that writes definition files.

### The MCP server

**Concept.** `registry mcp` starts Weaver as a server of the Model Context Protocol. An AI agent can then search the registry and fetch the full definition of a metric or attribute, with the unit, the description and the annotations. The server speaks JSON-RPC on standard input and output, and the AI client starts it as a child process.

**Try it.** [.mcp.json](.mcp.json) registers the server for Claude Code in this folder. Start a new session here, approve the server `weaver` and ask: "What does product.power_supply.voltage mean, who owns it and what are its limits?"

**Use cases.**

- An agent that writes instrumentation code uses the registered names and units.
- An agent that queries the data knows the unit of each metric and the team that owns it.

## The whole picture

| Stop | Weaver command | What it gives |
|---|---|---|
| 1 | `registry check` | One model from three levels |
| 2 | `registry check -p` | Organization rules and product rules on every change |
| 3 | `registry generate` | Alert rules, the export filter and the catalog |
| 4 | `registry live-check` | Findings per producer from the real stream |
| 5 | (Collector and Prometheus) | The generated files at work |
| 6 | `registry diff`, `registry check --baseline-registry` | Protection of the consumers |
| 7 | `registry infer`, `registry mcp` | A lower cost of writing and reading the registry |

## What Weaver does not do

1. **Weaver is not in the data path.** The Collector lets only registered data leave, and its configuration is generated from the registry.
2. **A class is a convention.** It consists of an annotation, a policy and a template. Weaver has no class concept.
3. **The draft from live data is a starting list.** A person must finish it.
4. **The export filter works on names only.** A registered metric with a wrong unit passes. Live-check reports it and does not block it.

## Not verified

- The `infer` step and the `emit` step after the last rename of the registries.
- The MCP server with a real AI client. A hand-written JSON-RPC session worked.
- The throughput and memory of live-check on a real stream.

Run `.\demo.ps1 down` to stop the stack.
