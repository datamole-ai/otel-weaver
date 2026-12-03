package after_resolution

import rego.v1

# Organization policy. It applies to every product registry and knows only
# the names of the organization registry.
#
# Rules:
#   organization_owner_missing            every metric and event names its owner
#   organization_export_class_invalid     every metric and event has a valid export class
#   organization_class_invalid            the class of a metric is one of the known classes
#   organization_class_attribute_missing  a metric of a parameter class references the subsystem
#   organization_limits_missing           a metric of the class parameter_with_limits declares limits
#   organization_limits_without_class     only a metric of the class parameter_with_limits declares limits
#   organization_limits_invalid           the limits have the form that the alert template expects
#
# The templates read these annotations without checks of their own.
# They are safe only for a registry that passes this policy.

# The export classes are placeholders.
allowed_export := {"closed", "service", "customer", "product"}

allowed_class := {"parameter", "parameter_with_limits"}

allowed_limit_level := {"warning", "critical"}

signals := array.concat(input.registry.metrics, input.registry.events)

deny contains finding if {
	some s in signals
	not has_owner(s)
	finding := organization_finding(
		"organization_owner_missing",
		sprintf("'%s' has no annotations.owner", [s.name]),
		{"signal": s.name}
	)
}

deny contains finding if {
	some s in signals
	not allowed_export[s.annotations.export]
	finding := organization_finding(
		"organization_export_class_invalid",
		sprintf("'%s' has no valid annotations.export", [s.name]),
		{"signal": s.name}
	)
}

deny contains finding if {
	some m in input.registry.metrics
	class := m.annotations.class
	not allowed_class[class]
	finding := organization_finding(
		"organization_class_invalid",
		sprintf("Metric '%s' has the unknown class '%v'", [m.name, class]),
		{"metric": m.name, "class": class}
	)
}

deny contains finding if {
	some m in input.registry.metrics
	allowed_class[m.annotations.class]
	not "organization.subsystem.name" in {a.key | some a in m.attributes}
	finding := organization_finding(
		"organization_class_attribute_missing",
		sprintf("Metric '%s' must reference 'organization.subsystem.name'", [m.name]),
		{"metric": m.name, "attribute": "organization.subsystem.name"}
	)
}

deny contains finding if {
	some m in input.registry.metrics
	m.annotations.class == "parameter_with_limits"
	limits_absent(m)
	finding := organization_finding(
		"organization_limits_missing",
		sprintf("Metric '%s' is a parameter with limits but declares no limits", [m.name]),
		{"metric": m.name}
	)
}

deny contains finding if {
	some m in input.registry.metrics
	m.annotations.limits
	not m.annotations.class == "parameter_with_limits"
	not class_unknown(m)
	finding := organization_finding(
		"organization_limits_without_class",
		sprintf("Metric '%s' declares limits but is not of the class 'parameter_with_limits'", [m.name]),
		{"metric": m.name}
	)
}

# The limits are a map of a level to a range.
deny contains finding if {
	some m in input.registry.metrics
	m.annotations.limits
	not is_object(m.annotations.limits)
	finding := organization_finding(
		"organization_limits_invalid",
		sprintf("The limits of metric '%s' must be a map of a level to a range", [m.name]),
		{"metric": m.name}
	)
}

# The level is one of the known levels.
deny contains finding if {
	some m in input.registry.metrics
	is_object(m.annotations.limits)
	some level, _ in m.annotations.limits
	not allowed_limit_level[level]
	finding := organization_finding(
		"organization_limits_invalid",
		sprintf("Metric '%s' has the unknown limit level '%v'", [m.name, level]),
		{"metric": m.name, "level": level}
	)
}

# The range has a numeric 'min', a numeric 'max' or both, and 'min' is below 'max'.
deny contains finding if {
	some m in input.registry.metrics
	is_object(m.annotations.limits)
	some level, range in m.annotations.limits
	not valid_range(range)
	finding := organization_finding(
		"organization_limits_invalid",
		sprintf("The limit '%v' of metric '%s' needs a numeric 'min' or 'max', with 'min' below 'max'", [level, m.name]),
		{"metric": m.name, "level": level}
	)
}

has_owner(s) if {
	is_string(s.annotations.owner)
	s.annotations.owner != ""
}

# An unknown class is reported once, by organization_class_invalid.
class_unknown(m) if {
	class := m.annotations.class
	not allowed_class[class]
}

limits_absent(m) if not m.annotations.limits

limits_absent(m) if m.annotations.limits == {}

valid_range(range) if {
	is_object(range)
	count(range) > 0
	count({key | some key, _ in range; not key in {"min", "max"}}) == 0
	count({key | some key, value in range; not is_number(value)}) == 0
	ordered(range)
}

ordered(range) if not "min" in object.keys(range)

ordered(range) if not "max" in object.keys(range)

ordered(range) if range.min < range.max

organization_finding(id, message, context) := {
	"id": id,
	"level": "violation",
	"message": message,
	"context": context,
}
