"""Prints short summaries of the files that the stack writes into the 'out' folder.

Usage:
  python tools/summary.py findings   the findings of Weaver per producer (out/findings.jsonl)
  python tools/summary.py report     the statistics of the live-check report (out/report.json)
  python tools/summary.py export     the signals in the local file and in the export file
"""

import json
import sys
from collections import Counter
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "out"


def read_lines(name):
    path = OUT / name
    if not path.exists():
        return []
    with path.open(encoding="utf-8") as handle:
        return [json.loads(line) for line in handle if line.strip()]


def table(header, rows):
    widths = [max(len(str(row[i])) for row in [header] + rows) for i in range(len(header))]
    for row in [header, ["-" * w for w in widths]] + rows:
        print("  ".join(str(cell).ljust(widths[i]) for i, cell in enumerate(row)))


def findings():
    counts = Counter()
    for batch in read_lines("findings.jsonl"):
        for resource in batch.get("resourceLogs", []):
            for scope in resource.get("scopeLogs", []):
                for record in scope.get("logRecords", []):
                    attrs = {a["key"]: a["value"].get("stringValue", "") for a in record.get("attributes", [])}
                    # The filter in .weaver.toml hides 'not_stable' in the report, but not in the OTLP logs.
                    if attrs.get("weaver.finding.id") == "not_stable":
                        continue
                    counts[(
                        attrs.get("weaver.finding.resource.attribute.service.name", "?"),
                        attrs.get("weaver.finding.level", ""),
                        attrs.get("weaver.finding.signal.name") or attrs.get("weaver.finding.signal.type", ""),
                        record.get("body", {}).get("stringValue", ""),
                    )] += 1
    if not counts:
        print("No findings in out/findings.jsonl.")
        return
    order = {"violation": 0, "improvement": 1, "information": 2}
    rows = [[s, l, sig, msg, n] for (s, l, sig, msg), n in sorted(counts.items(), key=lambda i: (i[0][0], order.get(i[0][1], 9), i[0][2]))]
    table(["Producer", "Level", "Signal", "Message", "Count"], rows)
    print()
    per_producer = Counter()
    for (service, level, _, _), n in counts.items():
        if level == "violation":
            per_producer[service] += n
    table(["Producer", "Violations"], [[s, n] for s, n in per_producer.most_common()])


def report():
    path = OUT / "report.json"
    if not path.exists():
        print("out/report.json does not exist. Run '.\\demo.ps1 report' first.")
        return
    stats = json.loads(path.read_text(encoding="utf-8"))["statistics"]
    print("Findings by level:", stats.get("advice_level_counts"))
    print("Registry coverage:", stats.get("registry_coverage"))
    print()
    rows = []
    for key, label in [
        ("seen_registry_metrics", "registered metric"),
        ("seen_non_registry_metrics", "NOT registered metric"),
        ("seen_registry_events", "registered event"),
        ("seen_non_registry_events", "NOT registered event"),
    ]:
        for name, count in stats.get(key, {}).items():
            rows.append([label, name, count])
    table(["Kind", "Name", "Seen"], rows)
    print()
    table(["Finding", "Count"], [[m, n] for m, n in sorted(stats.get("advice_message_counts", {}).items())])


def signal_names(name):
    names = Counter()
    for batch in read_lines(name):
        for resource in batch.get("resourceMetrics", []):
            for scope in resource.get("scopeMetrics", []):
                for metric in scope.get("metrics", []):
                    names[("metric", metric["name"])] += 1
        for resource in batch.get("resourceLogs", []):
            for scope in resource.get("scopeLogs", []):
                for record in scope.get("logRecords", []):
                    names[("event", record.get("eventName") or "(log without event name)")] += 1
    return names


def export():
    local = signal_names("local.jsonl")
    exported = signal_names("export.jsonl")
    rows = [[kind, name, local[(kind, name)], exported.get((kind, name), 0),
             "exported" if (kind, name) in exported else "stays on the instrument"]
            for kind, name in sorted(local)]
    if not rows:
        print("No data in out/local.jsonl. Run '.\\demo.ps1 send' first.")
        return
    table(["Kind", "Signal", "Local", "Export", "Result"], rows)


if __name__ == "__main__":
    commands = {"findings": findings, "report": report, "export": export}
    if len(sys.argv) != 2 or sys.argv[1] not in commands:
        print(__doc__)
        sys.exit(2)
    commands[sys.argv[1]]()
