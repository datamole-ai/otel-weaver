# Catalog of https://schemas.example.com/product/1.0.0

| Signal | Kind | Unit | Owner | Export | Attributes |
|---|---|---|---|---|---|
| `product.power_supply.voltage` | gauge | V | power-team | service | `organization.subsystem.name` (recommended, from https://schemas.example.com/organization/1.0.0), `product.group.name` (required, from this registry), `product.parameter.name` (required, from this registry) |
| `product.storage.used` | gauge | By | storage-team | service | `organization.subsystem.name` (recommended, from https://schemas.example.com/organization/1.0.0), `product.group.name` (required, from this registry), `product.parameter.name` (required, from this registry) |
| `product.error.notification` | event | | platform-team | service | `product.error.code`, `product.error.severity` |
