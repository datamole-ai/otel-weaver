package after_resolution

import rego.v1

# Product policy. It runs in addition to the organization policy.
# Every metric of the product carries the group name and the parameter name.
deny contains product_finding("product_attribute_missing", sprintf("Metric '%s' must reference '%s'", [m.name, key]), {"metric": m.name, "attribute": key}) if {
	some m in input.registry.metrics
	startswith(m.name, "product.")
	some key in {"product.group.name", "product.parameter.name"}
	not key in {a.key | some a in m.attributes}
}

product_finding(id, message, context) := {
	"id": id,
	"level": "violation",
	"message": message,
	"context": context,
}
