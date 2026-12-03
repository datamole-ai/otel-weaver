package after_resolution

import rego.v1

# Product policy. It runs in addition to the organization policy.
#
# Rules:
#   product_attribute_missing   every metric of the product references the sensor

deny contains finding if {
	some m in input.registry.metrics
	startswith(m.name, "product.")
	not "product.sensor.id" in {a.key | some a in m.attributes}
	finding := product_finding(
		"product_attribute_missing",
		sprintf("Metric '%s' must reference 'product.sensor.id'", [m.name]),
		{"metric": m.name, "attribute": "product.sensor.id"}
	)
}

product_finding(id, message, context) := {
	"id": id,
	"level": "violation",
	"message": message,
	"context": context,
}
