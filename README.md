# OpenTelemetry Weaver demonstrator

A local, runnable example of how OpenTelemetry Weaver supports a shared repository of semantic conventions. It shows a registry in three levels, rules that are checked on every change, files that are generated from the registry, and a comparison of live telemetry with the registry.

All organization, product and signal names are fictional. The registry is an illustration only.

## The idea: three levels

```mermaid
flowchart LR
    O["<b>Level 1: OpenTelemetry semantic conventions</b><br/>standard names such as service.name and device.id<br/>owner: the OpenTelemetry project"]
    G["<b>Level 2: organization/</b><br/>shared attributes, classes, policy and templates<br/>owner: the team that keeps the shared conventions"]
    P["<b>Level 3: product/</b><br/>metrics, events and attributes of one product<br/>owner: the product team"]
    O -->|extended by| G
    G -->|extended by| P
```

A product team writes only level 3. It references the names of the levels above, joins a class of the organization, and gets the checks and the generated files of the organization in return.

## What runs

The example is a device in the field. Several software components on it, called producers here, send telemetry to one local Collector. All data may be used on the device. Only registered data may leave the device, and the registry decides which data that is.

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

A simulator plays four producers on a device. An OpenTelemetry Collector plays the broker: it accepts all data, keeps all data locally and exports only the registered data. Weaver receives a copy of the stream and compares it with the registry. Prometheus evaluates the alert rules that Weaver generates from the limits in the registry.

## Folders

```
organization/            level 2, owned by the team that keeps the shared conventions
  registry/              what all products share
  policies/              organization policy, applies to every product
  templates/registry/    one template target per consumer: prometheus, collector, docs
product/                 level 3, owned by the product team
  registry-1.0/          product specification, version 1.0.0
  registry-1.1/          a proposed change of the product specification, version 1.1.0
  policies/              policy of the product
stack/                   what runs the demonstrator: Collector, Prometheus, simulator
examples/generated/      a copy of the files that Weaver generates
.github/workflows/       the checks that run on every pull request
.weaver.toml             Weaver settings: live-check compares every sender with product.resource
generated/, out/         written at run time, not in the repository
```

`organization/` and `product/` are what a real conventions repository would contain. Everything else exists to run and explain the demonstrator.

## Quick start

Docker Desktop, Python 3 and PowerShell on Windows are required. [stack/README.md](stack/README.md) has the details.

```powershell
.\demo.ps1 all      # runs the main steps in order, about 2 minutes
.\demo.ps1          # lists all steps
.\demo.ps1 down     # stops the stack
```

## Where to read next

| If you want to | Read |
|---|---|
| Understand the concepts step by step | [WALKTHROUGH.md](WALKTHROUGH.md) |
| See what the organization level offers and requires | [organization/README.md](organization/README.md) |
| See what a product team writes | [product/README.md](product/README.md) |
| See the generated files without running anything | [examples/generated/](examples/generated/) |
| Run the steps, or see the Weaver command behind each step | [stack/README.md](stack/README.md) |
| Know the limits of Weaver | [WALKTHROUGH.md, section "What Weaver does not do"](WALKTHROUGH.md#what-weaver-does-not-do) |
