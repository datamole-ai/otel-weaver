"""Simulates the producers on an instrument. Sends OTLP/JSON over HTTP to the Collector.

Only the standard library is used. The producers are:

  Power       conforms to the registry (backup battery voltage)
  Vacuum      registered metric, but with the unit 'mbar' and the legacy label 'LegacyParam'
  Stage       a metric that is not registered (old name)
  Controller  a registered event with an undefined enum value, and an event that is not registered

Usage:
  python tools/simulate.py                 send every 2 seconds until Ctrl+C
  python tools/simulate.py --once          send one round
  python tools/simulate.py --fault         battery voltage below the critical limit, so the alerts fire
"""

import argparse
import json
import random
import time
import urllib.request

SCHEMA_URL = "https://schemas.acme.example/hm/0.1.0"
DEVICE_ID = "DEV-0001"


def attr(key, value):
    if isinstance(value, bool):
        return {"key": key, "value": {"boolValue": value}}
    if isinstance(value, int):
        return {"key": key, "value": {"intValue": str(value)}}
    return {"key": key, "value": {"stringValue": value}}


def resource(service):
    return {"attributes": [attr("service.name", service), attr("device.id", DEVICE_ID)]}


def gauge(name, unit, value, attributes, now):
    point = {"timeUnixNano": now, "asDouble": value, "attributes": [attr(k, v) for k, v in attributes.items()]}
    return {"name": name, "unit": unit, "gauge": {"dataPoints": [point]}}


def metrics_payload(now, fault):
    voltage = 2.5 if fault else 3.3
    voltage += random.uniform(-0.05, 0.05)
    power = gauge(
        "hm.battery.voltage", "V", round(voltage, 3),
        {"hm.event.name": "BatteryEvent", "hm.parameter.name": "BatteryVoltage", "acme.subsystem.name": "Power"}, now)
    vacuum = gauge(
        "hm.vacuum.pressure", "mbar", random.uniform(0.000008, 0.000012),
        {"hm.event.name": "VacuumEvent", "LegacyParam": "Pressure"}, now)
    stage = gauge(
        "legacy_stage_x", "m", random.uniform(0.001, 0.002),
        {"hm.event.name": 42}, now)

    def block(service, scope, metric):
        return {
            "resource": resource(service),
            "scopeMetrics": [{"scope": {"name": scope, "version": "0.1.0"}, "schemaUrl": SCHEMA_URL, "metrics": [metric]}],
        }

    return {"resourceMetrics": [
        block("Power", "hm-agent", power),
        block("Vacuum", "hm-agent", vacuum),
        block("Stage", "hm-agent", stage),
    ]}


def logs_payload(now):
    error_event = {
        "timeUnixNano": now, "eventName": "acme.error.notification", "severityText": "ERROR",
        "body": {"stringValue": "Stage error"},
        "attributes": [attr("acme.error.code", 12345), attr("acme.error.severity", "Fatal")],
    }
    job = {
        "timeUnixNano": now, "eventName": "app.job.started",
        "body": {"stringValue": "Job started"},
        "attributes": [attr("app.job.id", "J-1")],
    }
    return {"resourceLogs": [{
        "resource": resource("Controller"),
        "scopeLogs": [{"scope": {"name": "fluent-bit"}, "logRecords": [error_event, job]}],
    }]}


def post(endpoint, path, payload):
    request = urllib.request.Request(
        endpoint + path, data=json.dumps(payload).encode(), headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=5) as response:
        response.read()


def main():
    parser = argparse.ArgumentParser(description="Simulates the producers on an instrument.")
    parser.add_argument("--endpoint", default="http://localhost:4318")
    parser.add_argument("--interval", type=float, default=2.0)
    parser.add_argument("--once", action="store_true", help="send one round and exit")
    parser.add_argument("--rounds", type=int, default=0, help="send this number of rounds and exit")
    parser.add_argument("--fault", action="store_true", help="battery voltage below the critical limit")
    args = parser.parse_args()

    rounds = 1 if args.once else args.rounds
    count = 0
    try:
        while True:
            now = str(time.time_ns())
            post(args.endpoint, "/v1/metrics", metrics_payload(now, args.fault))
            post(args.endpoint, "/v1/logs", logs_payload(now))
            count += 1
            print(f"round {count}: 3 metrics and 2 events sent" + (" (fault)" if args.fault else ""), flush=True)
            if rounds and count >= rounds:
                break
            time.sleep(args.interval)
    except KeyboardInterrupt:
        pass


if __name__ == "__main__":
    main()
