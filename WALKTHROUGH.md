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

Weaver is a tool for build time and test time. It is not a component of the data path. On the instrument, the OpenTelemetry Collector moves and filters the data.

All commands below run from the root folder of the demonstrator. `.\demo.ps1` runs the prepared steps, and `.\weaver.ps1` runs any Weaver command with the pinned release in Docker.

## Stop 1: the registry and its three levels

**Concept.** A registry can depend on another registry. A definition can then use a name from the other registry with the key word `ref`, and it does not repeat the definition. This is how one shared repository gets its levels.

The demonstrator has three levels:

| Level | Folder | Content |
|---|---|---|
| 1 | OpenTelemetry semantic conventions v1.45.0 (downloaded) | Standard names such as `service.name` and `device.id` |
| 2 | [registry/core/](registry/core/) | What all products share: the device identity and `acme.subsystem.name` |
| 3 | [registry/hm/](registry/hm/) | The product specification for health monitoring |

Each level has a `manifest.yaml` that gives its `schema_url` and its dependency on the level above.

**Placement rule.** A name belongs to the lowest level that all its users share. `hm.event.name` is a health monitoring concept, so the product registry defines it. `acme.subsystem.name` is common to all products, so the core defines it.

**Files to open.**

- [registry/core/common.yaml](registry/core/common.yaml): the core attribute and the two core classes.
- [registry/hm/hm.yaml](registry/hm/hm.yaml): the product attributes, two metrics and one event. In the attribute list of a metric (lines 50 to 55), `ref: hm.event.name` points to the same file and `ref: acme.subsystem.name` points one level up. The syntax is the same.
- [registry/hm/resource.yaml](registry/hm/resource.yaml): the identity that every producer must send.

**Try it.**

1. Run `.\demo.ps1 check`. Both registries pass.
2. Make a typo in one `ref` in `registry/hm/hm.yaml` and run it again. Weaver reports that the reference does not resolve. Fix the typo.

## Stop 2: the policy

**Concept.** `registry check` does two things. First, Weaver checks the form: the files are valid and every `ref` resolves. Second, it runs your own rules, which are called policies. Everything that is specific to the company belongs in a policy.

**Annotations.** The block `annotations` of a metric or event is free text for Weaver. The owner, the export class, the limits and the class (`acme_class`) live there. Only the policies and the templates give them a meaning.

**How to read a rule.** The policies are written in Rego, the language of Open Policy Agent:

```rego
deny contains acme_finding("acme_owner_missing", ...) if {
    some s in array.concat(input.registry.metrics, input.registry.events)
    not s.annotations.owner
}
```

Read it as: "for some signal `s` among the metrics and events, if `s` has no owner, add a finding". All lines of the body must hold. `some s in ...` tries every signal, so one rule gives one finding per signal that breaks it. The line `package after_resolution` at the top of the file means that the rule sees the resolved registry, with every `ref` replaced by its full definition.

**Two layers.** The check runs with `-p policies/acme -p policies/hm`, and Weaver combines both folders.

- [policies/acme/acme.rego](policies/acme/acme.rego) is the company policy. It requires an owner, a valid export class, limits for a parameter with limits, and the subsystem for every parameter. It knows only core names.
- [policies/hm/hm.rego](policies/hm/hm.rego) is the product policy. It requires the event name and the parameter name on every `hm.*` metric.

In a real repository the company policy lives once, next to the core registry. A product adds a policy only if it has rules of its own. Three details matter:

- A product policy can only add rules. This holds only if the shared pipeline owns the check command, so that a product cannot drop the company policy.
- All policies share one namespace. Give the helpers and the finding ids a prefix per team (`acme_`, `hm_`).
- The company policy must not mention product names.

**Try it.**

1. Delete `owner: power-team` in [registry/hm/hm.yaml](registry/hm/hm.yaml) and run `.\demo.ps1 check`. You get `acme_owner_missing` and exit code 1.
2. Put the line back, delete the `ref` to `hm.parameter.name` in one metric, and run the check again. You get `hm_attribute_missing`.
3. Restore the file.

The exit code is the whole mechanism of "checks on every change". The pipeline runs this command and blocks the merge when the code is not 0.

## Stop 3: the generated files

**Concept.** `registry generate` is a template engine on top of the resolved registry. Weaver hands the model to a set of Jinja templates and writes one file per template. Weaver does not know what an alert rule or a Collector filter is. All of that knowledge is in the templates.

The command behind `.\demo.ps1 generate` is:

```powershell
.\weaver.ps1 registry generate -r registry/hm --v2 --templates templates ops generated
```

`ops` is the target, which is the folder [templates/registry/ops/](templates/registry/ops/), and `generated` is the output folder.

**The three outputs.**

| File | Template | Purpose |
|---|---|---|
| `generated/alerts.yaml` | [alerts.yaml.j2](templates/registry/ops/alerts.yaml.j2) | Alert rules for Prometheus, one per limit in the registry. The owner becomes a label of the alert. |
| `generated/export-filter.yaml` | [export-filter.yaml.j2](templates/registry/ops/export-filter.yaml.j2) | A Collector processor that drops every metric and event whose name is not registered with an export class. |
| `generated/catalog.md` | [catalog.md.j2](templates/registry/ops/catalog.md.j2) | The documentation for people. |

[weaver.yaml](templates/registry/ops/weaver.yaml) in the same folder lists the templates and the names of the output files.

**Try it.**

1. Run `.\demo.ps1 generate` and open the three files in `generated/`.
2. Compare `generated/alerts.yaml` with the limits in [registry/hm/hm.yaml](registry/hm/hm.yaml). The battery voltage has two levels with a minimum and a maximum, which gives four rules. The pressure has two levels with a maximum only, which gives two rules.
3. Change one limit, generate again and see the rule change. Set it back.

**What to notice.**

- The policy protects the template. The template reads the owner without a check, and this is safe only because the policy stops a registry without an owner.
- A class is this combination: an annotation, a policy that enforces it and a template that reads it. A product team sets `acme_class: parameter_with_limits`, and the company templates do the rest.
- Generated files are build output. Nobody edits them, and they are not in the repository.

## Stop 4: the live stream and live-check

**Concept.** `registry live-check` compares real telemetry with the registry and writes a finding for each difference. It only reports. It gets a copy of the stream, and it never stops or changes data.

**How a command line tool receives a stream.** The command does not exit. It starts a server inside the process and listens on two ports:

- Port 4317 accepts OTLP over gRPC. For the Collector, Weaver looks like any other OTLP backend.
- Port 4320 is the admin port. It serves `/health`, `/stop`, `/report` and `/shutdown` over HTTP. The report is JSON. Weaver has no web page.

Live-check can also read recorded telemetry from a file or from standard input and then exit. In a test pipeline it runs only for the length of the integration tests, and this is the form to recommend to product teams.

**The setup.** [docker-compose.yaml](docker-compose.yaml) runs three containers:

- The simulator [tools/simulate.py](tools/simulate.py) plays four producers and sends to the Collector.
- The Collector plays the broker. It sends a copy of everything to Weaver ([collector/otelcol.yaml](collector/otelcol.yaml), exporter `otlp/weaver`).
- Weaver runs live-check against `registry/hm`.

Weaver returns the findings in two ways. The report on port 4320 is a summary of one session. With the option `--emit-otlp-logs`, Weaver also sends every finding as an OTLP log record back to the Collector, which writes them to `out/findings.jsonl`.

**The four producers.**

| Producer | What it sends | What live-check says |
|---|---|---|
| Power | The battery voltage exactly as registered | Nothing |
| Vacuum | The registered pressure, with the unit `mbar`, the legacy label `LegacyParam` and no parameter name | Wrong unit, unknown attribute, required attribute missing |
| Stage | The old name `legacy_stage_x`, and `hm.event.name` as a number | Metric not registered, wrong type |
| Controller | The registered event with the severity "Fatal", and the event `app.job.started` | Value not in the enum, event not registered |

**Try it.**

1. `.\demo.ps1 up` starts the stack.
2. `.\demo.ps1 send` sends a few rounds.
3. `.\demo.ps1 findings` shows the findings per producer.
4. `.\demo.ps1 report` stops the session, downloads the report to `out/report.json`, prints a summary and starts Weaver again.

**What to notice.**

- The findings per producer are the reason for a team to register its data. Each team gets its own list of what to fix.
- [.weaver.toml](.weaver.toml) tells live-check to compare every resource with the group `acme.hm.resource`. A producer without `device.id` would get a finding.
- Live-check in v0.28.0 accepts only OTLP over gRPC, without TLS and without compression.

## Stop 5: the export rule and the alerts

### The export rule

**Concept.** The Collector has two kinds of pipelines over the same input. The local pipelines have no filter, so everything is accepted and kept in `out/local.jsonl`. The export pipelines pass the data through the generated processor `filter/registered_only`, and write to `out/export.jsonl`. That file stands for the destination outside the instrument.

The Collector starts with two configuration files and merges them. [collector/otelcol.yaml](collector/otelcol.yaml) is written by hand and names the processor. `generated/export-filter.yaml` defines it.

**Try it.**

1. Run `.\demo.ps1 export`. Five signals are in the local file and three are in the export file.
2. The two missing signals are `legacy_stage_x` and `app.job.started`, which nobody registered.
3. The pressure of the vacuum producer is in the export, with its wrong unit and its legacy label. The filter looks only at the name.
4. Optional: set `export: closed` on the pressure metric. Run `.\demo.ps1 generate`, `docker compose restart collector`, `.\demo.ps1 send` and `.\demo.ps1 export`. The metric no longer leaves, and it is still in the local file. Set it back and repeat the generate and restart steps.

**What to notice.**

- Weaver wrote the filter at build time, and the Collector enforces it alone. A new registration reaches the instrument only when the new file is delivered and the Collector restarts.
- The template uses the export class only as yes or no. A real setup with several destinations would generate one filter per destination.

### The alerts

**Concept.** The Collector also sends all metrics to Prometheus, which evaluates the six generated rules. Prometheus replaces the dots of the names with underscores, so the rules use names such as `hm_battery_voltage`.

**Try it.**

1. Run `.\demo.ps1 alerts`. Six rules are loaded and none fires.
2. Run `.\demo.ps1 send -Fault`. The power producer now sends about 2.5 V.
3. Run `.\demo.ps1 alerts` again, or open http://localhost:9090/alerts. The warning rule (below 2.9) and the critical rule (below 2.7) fire.
4. Run `.\demo.ps1 send` to return to normal values.

**What to notice.**

- The power team wrote only the limits in the registry. Nobody wrote an alert rule by hand.
- The rules work on all data, and not only on exported data. Prometheus sits before the export filter.
- The pressure rules never fire here. The vacuum producer sends values in `mbar` and the limits are in Pa, and a rule does not know the unit. Live-check found this mistake in stop 4, which shows why the two tools belong together.
- Prometheus only decides that an alert fires. Sending it to a person is the job of Alertmanager, which the demonstrator does not run.

## Stop 6: a change of the registry

**Concept.** A registry is a contract, because dashboards, alert rules and the export filter depend on its names and units. Weaver compares a new version with the old one, which is called the baseline, in two ways:

- `registry diff` describes the change for the reviewer.
- `registry check` with `--baseline-registry` judges the change. It fails when the change breaks compatibility.

**The setup.** [registry/hm-next/](registry/hm-next/) is a proposed version 0.2.0 and plays the role of a pull request. It changes the unit of the battery voltage from V to mV, removes the pressure metric and adds the metric `hm.stage.position_x`. The second folder exists only because the demonstrator is not a git repository. In a real repository the baseline is the last published version.

**Try it.**

1. Run `.\demo.ps1 change`. The diff lists one added and one removed metric. The compatibility check fails with `compatibility_metric_missing` and exit code 1.
2. Run `.\demo.ps1 change -Stable`. A second finding appears, `compatibility_metric_changed_unit`.

**What to notice.**

- The compatibility policy comes from the OpenTelemetry project. The script passes a git URL to `-p`, and Weaver downloads it. You do not write the rules for "what is a breaking change" yourself.
- Stability decides how strict the check is. For a definition with `stability: development`, a change of the unit is allowed. For a stable definition it is a violation. A removed metric is a violation in both cases.
- The diff of v0.28.0 does not show changed fields. A reviewer who reads only the diff would miss the change from V to mV.
- Stability supports the low entry bar. A team registers its data as `development` and can still change it. When consumers depend on a metric, the team sets it to `stable`, and the pipeline then protects the consumers.
- To retire a metric, mark it as deprecated in the registry and keep the definition. Do not delete it.

`.\demo.ps1 package` shows the publishing side. It writes the resolved registry and a manifest for the `schema_url`.

## Stop 7: the draft from live data and the MCP server

### The draft from live data

**Concept.** `registry infer` is the reverse of live-check. It receives a stream and writes a registry file that describes what it saw. A team with telemetry and no registry gets a first draft in a minute. The command is experimental in v0.28.0.

**Try it.** Run `.\demo.ps1 infer`. The script swaps the live-check container for an infer container, sends two rounds and prints `out/inferred/registry.yaml`.

**What to notice.**

- The draft copies the mistakes of the stream: the unit `mbar`, the attribute `LegacyParam` and the old stage name.
- The draft has no descriptions, owners, export classes, limits or classes. Those parts give the benefits of stops 3 and 5.
- The draft is one flat file. A person decides what is a reference to the core.

The draft removes the typing, and it does not remove the thinking. The conversion of an existing model, for example LegacyParam, is not a Weaver feature. It would be a script of your own that writes definition files.

### The MCP server

**Concept.** `registry mcp` starts Weaver as a server of the Model Context Protocol. An AI agent can then search the registry and fetch the full definition of a metric or attribute, with the unit, the description and the annotations. The server speaks JSON-RPC on standard input and output, and the AI client starts it as a child process.

**Try it.** [.mcp.json](.mcp.json) registers the server for Claude Code in this folder. Start a new session here, approve the server `weaver` and ask: "What does hm.battery.voltage mean, who owns it and what are its limits?"

**Use cases.**

- An agent that writes instrumentation code uses the registered names and units.
- An agent that queries the data knows the unit of each metric and the team that owns it.

## The whole picture

| Stop | Weaver command | What it gives |
|---|---|---|
| 1 | `registry check` | One model from three levels |
| 2 | `registry check -p` | Company rules and product rules on every change |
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

- The `infer` step and the `change -Stable` step after the last restructure of the core registry.
- The MCP server with a real AI client. A hand-written JSON-RPC session worked.
- The throughput and memory of live-check on a real stream.

Run `.\demo.ps1 down` to stop the stack.
