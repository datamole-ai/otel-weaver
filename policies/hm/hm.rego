package after_resolution

import rego.v1

# Product policy of health monitoring. It runs in addition to the company policy.
# Every health monitoring metric carries the event name and the parameter name.
deny contains hm_finding("hm_attribute_missing", sprintf("Metric '%s' must reference '%s'", [m.name, key]), {"metric": m.name, "attribute": key}) if {
	some m in input.registry.metrics
	startswith(m.name, "hm.")
	some key in {"hm.event.name", "hm.parameter.name"}
	not key in {a.key | some a in m.attributes}
}

hm_finding(id, message, context) := {
	"id": id,
	"level": "violation",
	"message": message,
	"context": context,
}
