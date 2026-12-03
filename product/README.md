# Level 3: the product

This folder holds what one product team writes. It defines the signals of the product and references everything else from the levels above.

| Folder | Content |
|---|---|
| [registry-1.0/](registry-1.0/) | The product specification, version 1.0.0 |
| [registry-1.1/](registry-1.1/) | A proposed change of the specification. The `change` step of the demonstrator compares it with version 1.0. |
| [policies/](policies/) | The rules that this product adds to the organization policy |

## The files of a product registry

Weaver merges all definition files of a registry. The split into files is for the reader.

| File | Content |
|---|---|
| [manifest.yaml](registry-1.0/manifest.yaml) | The identity of the registry (`schema_url` with the version) and the dependency on the organization registry |
| [attributes.yaml](registry-1.0/attributes.yaml) | The attributes that only this product has |
| [metrics.yaml](registry-1.0/metrics.yaml) | The metrics, with their class, owner, export class and limits |
| [events.yaml](registry-1.0/events.yaml) | The events |
| [resource.yaml](registry-1.0/resource.yaml) | The resource attributes that every producer of the product sends |

## What a product team writes for one metric

```yaml
- name: product.power_supply.voltage
  brief: Supply voltage.
  instrument: gauge
  unit: V
  stability: stable
  attributes:
    - ref: product.sensor.id              # defined by this product
      requirement_level: required
    - ref: organization.subsystem.name    # defined by the organization
      requirement_level: recommended
  annotations:
    class: parameter_with_limits          # a class of the organization
    owner: power-team
    export: service
    limits:
      warning: { min: 2.9, max: 3.6 }
      critical: { min: 2.7, max: 3.8 }
```

## What the product gets for it

- Four alert rules for this metric, one per limit, with the owner as a label.
- A place in the export filter, because the export class is not `closed`.
- An entry in the catalog.
- A check of the real telemetry: live-check reports a wrong unit, a missing `product.sensor.id` or an unknown attribute.
- Protection of the consumers: the definition is stable, so a compatibility check rejects a change of the unit and the removal of the metric. The `change` step of the demonstrator shows it.

[../organization/README.md](../organization/README.md) lists the classes and the annotations in full.

## Names that this product defines

| Name | Kind | Meaning |
|---|---|---|
| `product.sensor.id` | attribute | The sensor that measured the value |
| `product.error.code`, `product.error.severity` | attributes | The code and the severity of an error notification |
| `product.power_supply.voltage` | metric | Supply voltage, in V, with limits |
| `product.storage.used` | metric | Used storage space, in bytes, with limits |
| `product.error.notification` | event | An error notification of the device software |
| `product.resource` | attribute group | The resource attributes of every producer |

## The rule of the product policy

[policies/product.rego](policies/product.rego) adds one rule to the organization policy.

| Finding | Meaning |
|---|---|
| `product_attribute_missing` | A metric of the product does not reference `product.sensor.id` |
