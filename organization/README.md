# Level 2: the organization

This folder holds what all products share. A product registry names this level as a dependency and gets its names, its rules and its generated files.

| Folder | Content |
|---|---|
| [registry/](registry/) | The shared attribute and the attribute groups |
| [policies/](policies/) | The rules that every product registry must pass |
| [templates/registry/](templates/registry/) | The templates that generate files from any product registry |

## Names that this level defines

| Name | Kind | Meaning |
|---|---|---|
| `organization.subsystem.name` | attribute | The subsystem of the device to which a signal belongs |
| `organization.device.identity` | attribute group | The resource attributes that every producer sends: `device.id` and `service.name` are required, `device.model.identifier` is recommended. All three are OpenTelemetry names. |
| `organization.class.parameter` | attribute group | The attributes of a metric of a parameter class |

## Annotations that this level understands

Weaver stores annotations and gives them no meaning. The policy and the templates of this level read these four:

| Annotation | On | Required | Values | Used by |
|---|---|---|---|---|
| `owner` | metrics and events | yes | the name of a team | policy, alert label, catalog |
| `export` | metrics and events | yes | `closed`, `service`, `customer`, `product` | policy, export filter. `closed` means that the signal stays on the device. |
| `class` | metrics | no | `parameter`, `parameter_with_limits` | policy, catalog |
| `limits` | metrics | for `parameter_with_limits`, and only there | a map of the levels `warning` and `critical` to a range with `min`, `max` or both, for example `warning: { min: 2.9, max: 3.6 }` | policy, alert rules, catalog |

The four export classes are placeholders.

## Classes

A class is a convention of this level, because Weaver has no class concept. A metric joins a class with the annotation `class`. The policy enforces what the class requires, and the templates give what the class promises.

| Class | The metric must reference | The metric must declare | The product gets |
|---|---|---|---|
| `parameter` | `organization.subsystem.name` | `owner`, `export` | a catalog entry, a place in the export filter |
| `parameter_with_limits` | `organization.subsystem.name` | `owner`, `export`, `limits` | the same, plus one alert rule per limit |

A signal without a class still needs `owner` and `export`.

## Rules of the policy

[policies/organization.rego](policies/organization.rego) reports these violations. A violation makes `weaver registry check` exit with code 1.

| Finding | Meaning |
|---|---|
| `organization_owner_missing` | A metric or event has no `owner` |
| `organization_export_class_invalid` | A metric or event has no `export`, or a value that is not in the list |
| `organization_class_invalid` | A metric has a `class` that is not in the table of the classes |
| `organization_class_attribute_missing` | A metric of a parameter class does not reference `organization.subsystem.name` |
| `organization_limits_missing` | A metric of the class `parameter_with_limits` has no `limits` |
| `organization_limits_without_class` | A metric has `limits` and is not of the class `parameter_with_limits` |
| `organization_limits_invalid` | A level is not `warning` or `critical`, or a range has no numeric `min` or `max`, or `min` is not below `max` |

The templates read the annotations without checks of their own. They are safe only for a registry that passes this policy, so a pipeline must run the check before it generates files.

## Generated files

There is one template target per tool that consumes the output.

| Target | Output | Content |
|---|---|---|
| [prometheus](templates/registry/prometheus/) | `alerts.yaml` | One alert rule per limit of every metric with `limits`. The owner becomes a label. |
| [collector](templates/registry/collector/) | `export.filter.yaml` | A Collector processor that drops every metric and event that is not registered, or that has the export class `closed` |
| [docs](templates/registry/docs/) | `catalog.md` | A page per registry with the description, unit, class, limits, owner and attributes of every signal |

[../examples/generated/](../examples/generated/) shows the three outputs for the product registry of this repository.

The middle folder `registry` in the template path is a convention of Weaver.

## How a product uses this level

1. The manifest of the product registry names this registry as a dependency.
2. The pipeline checks the product with this policy: `weaver registry check -r <product registry> --v2 -p organization/policies`.
3. The pipeline generates the files: `weaver registry generate -r <product registry> --v2 --templates organization/templates <target> <output folder>`.

## Known limits

**The two attribute groups are not used yet.** A product metric should include the group `organization.class.parameter`, and the resource group of a product should include `organization.device.identity`. Weaver v0.28.0 cannot include a group of a dependency registry. This is issue 1843 of open-telemetry/weaver, which was closed in November 2026 with pull request 1918, so a later release should have the fix. Until then the two groups only state the intent:

- A product metric references `organization.subsystem.name` directly, and the policy checks that it does.
- A product writes its own resource group, and no rule checks that it contains `device.id` and `service.name`.

**The identity uses attributes that are not stable.** The groups are marked stable, and they require `device.id`, which OpenTelemetry 1.45.0 still marks as "development". Live-check reports this for every producer, and `.weaver.toml` hides the finding. An organization must decide whether it accepts that risk or waits for the attribute to become stable.

**The alert rules assume one Prometheus setting.** The rule names are the metric names with underscores and without a unit suffix. Prometheus stores OTLP metrics that way only with `otlp.translation_strategy: UnderscoreEscapingWithoutSuffixes`. With the default setting the rules would match nothing. The setting also means that data with a wrong unit lands in the same series as correct data.
