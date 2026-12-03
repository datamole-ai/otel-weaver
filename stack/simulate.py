"""Simulates the producers on a device. Sends OTLP/JSON over HTTP to the Collector.

Only the standard library is used. The producers are:

  Power       conforms to the registry (supply voltage)
  Storage     registered metric, but with the unit 'GiBy' and the legacy label 'Sensor'
  Thermal     a metric that is not registered (old name)
  Controller  a registered event with an undefined enum value, and an event that is not registered

Usage:
  python stack/simulate.py                 send every 2 seconds until Ctrl+C
  python stack/simulate.py --once          send one round
  python stack/simulate.py --fault         supply voltage below the critical limit, so the alerts fire
"""

import argparse
import json
import random
import time
import urllib.request

SCHEMA_URL = "https://schemas.example.com/product/1.0.0"
DEVICE_ID = "DEV-0001"
DEVICE_MODEL = "model-a"


def attr(key, value):
    if isinstance(value, bool):
        return {"key": key, "value": {"boolValue": value}}
    if isinstance(value, int):
        return {"key": key, "value": {"intValue": str(value)}}
    return {"key": key, "value": {"stringValue": value}}


def resource(service):
    return {"attributes": [
        attr("service.name", service),
        attr("device.id", DEVICE_ID),
        attr("device.model.identifier", DEVICE_MODEL),
    ]}


def gauge(name, unit, value, attributes, now):
    point = {"timeUnixNano": now, "asDouble": value, "attributes": [attr(k, v) for k, v in attributes.items()]}
    return {"name": name, "unit": unit, "gauge": {"dataPoints": [point]}}


def metrics_payload(now, fault):
    voltage = 2.5 if fault else 3.3
    voltage += random.uniform(-0.05, 0.05)
    power = gauge(
        "product.power_supply.voltage", "V", round(voltage, 3),
        {"product.sensor.id": "psu-1", "organization.subsystem.name": "Power"}, now)
    storage = gauge(
        "product.storage.used", "GiBy", round(random.uniform(40, 45), 2),
        {"Sensor": "disk-1"}, now)
    thermal = gauge(
        "legacy_temp_1", "Cel", round(random.uniform(30, 35), 1),
        {"channel": 1}, now)

    def block(service, scope, metric):
        return {
            "resource": resource(service),
            "scopeMetrics": [{"scope": {"name": scope, "version": "0.1.0"}, "schemaUrl": SCHEMA_URL, "metrics": [metric]}],
        }

    return {"resourceMetrics": [
        block("Power", "product-agent", power),
        block("Storage", "product-agent", storage),
        block("Thermal", "product-agent", thermal),
    ]}


def logs_payload(now):
    error_event = {
        "timeUnixNano": now, "eventName": "product.error.notification", "severityText": "ERROR",
        "body": {"stringValue": "Thermal error"},
        "attributes": [attr("product.error.code", 12345), attr("product.error.severity", "Fatal")],
    }
    job = {
        "timeUnixNano": now, "eventName": "app.job.started",
        "body": {"stringValue": "Job started"},
        "attributes": [attr("app.job.id", "J-1")],
    }
    return {"resourceLogs": [{
        "resource": resource("Controller"),
        "scopeLogs": [{"scope": {"name": "product-agent"}, "logRecords": [error_event, job]}],
    }]}


def post(endpoint, path, payload):
    request = urllib.request.Request(
        endpoint + path, data=json.dumps(payload).encode(), headers={"Content-Type": "application/json"})
    with urllib.request.urlopen(request, timeout=5) as response:
        response.read()


def main():
    parser = argparse.ArgumentParser(description="Simulates the producers on a device.")
    parser.add_argument("--endpoint", default="http://localhost:4318")
    parser.add_argument("--interval", type=float, default=2.0)
    parser.add_argument("--once", action="store_true", help="send one round and exit")
    parser.add_argument("--rounds", type=int, default=0, help="send this number of rounds and exit")
    parser.add_argument("--fault", action="store_true", help="supply voltage below the critical limit")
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
