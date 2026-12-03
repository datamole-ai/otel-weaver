package after_resolution

import rego.v1

# Company policy for every product registry. It knows only the names of the core registry.
# The four export classes are placeholders.
allowed_export := {"closed", "service", "customer", "product"}

# Every metric and event names its owner.
deny contains acme_finding("acme_owner_missing", sprintf("'%s' has no annotations.owner", [s.name]), {"signal": s.name}) if {
	some s in array.concat(input.registry.metrics, input.registry.events)
	not s.annotations.owner
}

# Every metric and event has an export class from the agreed list.
deny contains acme_finding("acme_export_class_invalid", sprintf("'%s' has no valid annotations.export", [s.name]), {"signal": s.name}) if {
	some s in array.concat(input.registry.metrics, input.registry.events)
	not allowed_export[s.annotations.export]
}

# A metric of the class "parameter_with_limits" declares at least one limit.
deny contains acme_finding("acme_limits_missing", sprintf("Metric '%s' is a parameter with limits but declares no limits", [m.name]), {"metric": m.name}) if {
	some m in input.registry.metrics
	m.annotations.acme_class == "parameter_with_limits"
	not m.annotations.limits
}

# A metric of a parameter class names its subsystem (the core class "component signal").
deny contains acme_finding("acme_class_attribute_missing", sprintf("Metric '%s' must reference 'acme.subsystem.name'", [m.name]), {"metric": m.name, "attribute": "acme.subsystem.name"}) if {
	some m in input.registry.metrics
	startswith(m.annotations.acme_class, "parameter")
	not "acme.subsystem.name" in {a.key | some a in m.attributes}
}

acme_finding(id, message, context) := {
	"id": id,
	"level": "violation",
	"message": message,
	"context": context,
}
