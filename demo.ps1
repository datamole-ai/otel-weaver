# Demonstrator of OpenTelemetry Weaver. Run '.\demo.ps1' without arguments for the list of steps.
# Requires Docker Desktop and Python 3. Works in Windows PowerShell 5.1 and PowerShell 7.
param(
    [Parameter(Position = 0)][string]$Step = "help",
    [switch]$Fault,       # send: battery voltage below the critical limit
    [int]$Rounds = 5,     # send: number of rounds
    [switch]$Stable,      # change: treat all definitions as stable
    [switch]$Raw          # show the full Weaver output, with all upstream warnings
)

$ErrorActionPreference = "Continue"
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Set-Location $PSScriptRoot
$WeaverImage = "otel/weaver:v0.28.0"
$CompatPolicy = "https://github.com/open-telemetry/opentelemetry-weaver-packages.git[policies/check/backwards-compatibility]"

function Write-Title([string]$Text) { Write-Host ""; Write-Host "== $Text" -ForegroundColor Cyan }

# Runs Weaver in Docker. Hides the warnings about the upstream OpenTelemetry files, unless -Raw is set.
function Invoke-Weaver {
    $cmdArgs = $args
    Write-Host ("> weaver " + ($cmdArgs -join " ")) -ForegroundColor DarkGray
    # cmd merges the two output streams, so that PowerShell 5.1 does not wrap the lines of stderr.
    $quoted = ($cmdArgs | ForEach-Object { '"' + $_ + '"' }) -join " "
    $lines = & cmd /c "docker run --rm -e HOME=/tmp -v `"${PSScriptRoot}:/work`" -w /work $WeaverImage $quoted 2>&1"
    $code = $LASTEXITCODE
    if (-not $Raw) {
        # A warning starts with the sign U+26A0 and continues on lines that start with U+2502.
        $kept = @(); $skipping = $false; $lastBlank = $true
        foreach ($line in $lines) {
            if ($line -match ("^\s*" + [char]0x26A0 + "\s+(File format|The registry manifest at|The signal group|Invalid attribute definition)")) { $skipping = $true; continue }
            if ($skipping -and $line -match ("^\s*" + [char]0x2502)) { continue }
            $skipping = $false
            if ($line -match "Diagnostic report") { continue }
            $blank = ($line.Trim() -eq "")
            if ($blank -and $lastBlank) { continue }
            $lastBlank = $blank
            $kept += $line
        }
        $lines = $kept
    }
    $lines | ForEach-Object { Write-Host $_ }
    if ($code -eq 0) { Write-Host "exit code 0" -ForegroundColor Green } else { Write-Host "exit code $code" -ForegroundColor Red }
    $script:WeaverExit = $code
}

function Step-Check {
    Write-Title "Level 2: core registry (what all products share), depends on OpenTelemetry 1.45.0"
    Invoke-Weaver registry check -r registry/core --v2
    Write-Title "Level 3: product registry, checked with the company policy and the product policy"
    Invoke-Weaver registry check -r registry/hm --v2 -p policies/acme -p policies/hm
}

function Step-Generate {
    Write-Title "Generate alert rules, the export filter and the catalog page from the registry"
    New-Item -ItemType Directory -Force generated, out | Out-Null
    Invoke-Weaver registry generate -r registry/hm --v2 --templates templates ops generated
    Get-ChildItem generated | ForEach-Object { Write-Host ("  generated/" + $_.Name) }
}

function Step-Up {
    Step-Generate
    Write-Title "Start the stack: Collector (broker), Weaver live-check, Prometheus"
    docker compose up -d --wait
    Start-Sleep -Seconds 3
    Write-Host "Collector OTLP: localhost:4317 (gRPC), localhost:4318 (HTTP)"
    Write-Host "Weaver admin:   http://localhost:4320/health"
    Write-Host "Prometheus:     http://localhost:9090/alerts"
}

function Step-Send {
    Write-Title "Simulated producers send telemetry to the Collector"
    $simArgs = @("tools/simulate.py", "--rounds", "$Rounds")
    if ($Fault) { $simArgs += "--fault" }
    python @simArgs
    Start-Sleep -Seconds 3
}

function Step-Findings {
    Write-Title "Findings of Weaver, returned as OTLP logs, per producer (out/findings.jsonl)"
    python tools/summary.py findings
}

function Step-Report {
    Write-Title "Live-check report (out/report.json). Weaver stops and starts again."
    curl.exe -s -X POST localhost:4320/stop | Out-Null
    curl.exe -s localhost:4320/report -o out/report.json
    curl.exe -s -X POST localhost:4320/shutdown | Out-Null
    python tools/summary.py report
    docker compose up -d --wait weaver 2>&1 | Out-Null
}

function Step-Export {
    Write-Title "Accept all data, export only registered data (out/local.jsonl and out/export.jsonl)"
    python tools/summary.py export
}

function Step-Alerts {
    Write-Title "Alert rules generated from the limits in the registry, evaluated by Prometheus"
    Start-Sleep -Seconds 6
    $rules = (curl.exe -s "http://localhost:9090/api/v1/rules" | ConvertFrom-Json).data.groups.rules
    $rules | ForEach-Object { [pscustomobject]@{ Alert = $_.name; Expr = $_.query; Owner = $_.labels.owner; State = $_.state } } | Format-Table -AutoSize | Out-String | Write-Host
    Write-Host "Send a fault with '.\demo.ps1 send -Fault' and run this step again. UI: http://localhost:9090/alerts"
}

function Step-Infer {
    Write-Title "Weaver drafts a registry from the live stream (experimental)"
    docker compose stop weaver 2>&1 | Out-Null
    docker compose --profile infer up -d infer 2>&1 | Out-Null
    Start-Sleep -Seconds 6
    python tools/simulate.py --rounds 2 --interval 1
    Start-Sleep -Seconds 6
    curl.exe -s -X POST localhost:4321/stop | Out-Null
    Start-Sleep -Seconds 3
    docker compose --profile infer logs infer --no-log-prefix --tail 3
    docker compose --profile infer rm -sf infer 2>&1 | Out-Null
    docker compose up -d --wait weaver 2>&1 | Out-Null
    Write-Host ""
    if (Test-Path out/inferred/registry.yaml) { Get-Content out/inferred/registry.yaml } else { Write-Host "No draft was written." -ForegroundColor Red }
}

function Step-Change {
    Write-Title "A proposed change: registry/hm-next (0.2.0) against registry/hm (0.1.0)"
    Write-Host "The change sets the unit of the battery voltage to mV, removes the pressure metric and adds a stage metric."
    Invoke-Weaver registry diff -r registry/hm-next --baseline-registry registry/hm --v2
    if ($Stable) {
        Write-Title "The same check when both versions are marked 'stable' (copies in out/stable)"
        Remove-Item -Recurse -Force out/stable -ErrorAction SilentlyContinue
        foreach ($name in "core", "hm", "hm-next") {
            New-Item -ItemType Directory -Force "out/stable/$name" | Out-Null
            Get-ChildItem "registry/$name" -Filter *.yaml | ForEach-Object {
                $content = [IO.File]::ReadAllText($_.FullName) -replace "stability: development", "stability: stable" -replace "registry_path: registry/core", "registry_path: out/stable/core"
                [IO.File]::WriteAllText((Join-Path $PSScriptRoot "out/stable/$name/$($_.Name)"), $content)
            }
        }
        Invoke-Weaver registry check -r out/stable/hm-next --baseline-registry out/stable/hm --v2 -p $CompatPolicy
    } else {
        Write-Title "Compatibility policy of the OpenTelemetry project. Exit code 1 blocks the merge."
        Invoke-Weaver registry check -r registry/hm-next --baseline-registry registry/hm --v2 -p $CompatPolicy
        Write-Host "The unit change is not reported, because the metric has the stability 'development'. Run '.\demo.ps1 change -Stable'."
    }
}

function Step-Emit {
    Write-Title "Weaver emits one conforming example of every registered signal"
    Write-Host "> weaver registry emit -r registry/hm --v2 --endpoint http://collector:4317" -ForegroundColor DarkGray
    docker run --rm --network weaver-poc_default -e HOME=/tmp -v "${PSScriptRoot}:/work" -w /work $WeaverImage registry emit -r registry/hm --v2 --endpoint http://collector:4317 2>&1 | Select-Object -Last 3
    Start-Sleep -Seconds 3
}

function Step-Package {
    Write-Title "Package the registry for publishing at its schema_url (out/package)"
    Invoke-Weaver registry package -r registry/hm --v2 -o out/package --resolved-registry-uri https://schemas.acme.example/hm/0.1.0/resolved.yaml
    if (Test-Path out/package/manifest.yaml) { Get-Content out/package/manifest.yaml }
}

function Step-Mcp {
    Write-Title "MCP server on the registry"
    Write-Host "The file .mcp.json registers the server 'weaver' for Claude Code in this folder."
    Write-Host "Start Claude Code here and ask, for example: 'What does hm.battery.voltage mean and who owns it?'"
    Write-Host "Manual start (JSON-RPC on standard input and output):"
    Write-Host "  .\weaver.ps1 registry mcp -r registry/hm --v2"
}

function Step-Down {
    docker compose --profile infer down
}

function Step-Clean {
    Step-Down
    Remove-Item -Recurse -Force out, generated -ErrorAction SilentlyContinue
    Write-Host "Removed the folders 'out' and 'generated'."
}

function Step-All {
    Step-Check; Step-Up; Step-Send; Step-Findings; Step-Report; Step-Export; Step-Alerts
    $script:Fault = $true; Step-Send; Step-Alerts
    Step-Change; Step-Package
}

switch ($Step.ToLower()) {
    "check"    { Step-Check }
    "generate" { Step-Generate }
    "up"       { Step-Up }
    "send"     { Step-Send }
    "findings" { Step-Findings }
    "report"   { Step-Report }
    "export"   { Step-Export }
    "alerts"   { Step-Alerts }
    "infer"    { Step-Infer }
    "change"   { Step-Change }
    "emit"     { Step-Emit }
    "package"  { Step-Package }
    "mcp"      { Step-Mcp }
    "down"     { Step-Down }
    "clean"    { Step-Clean }
    "all"      { Step-All }
    default {
        Write-Host @"
Usage: .\demo.ps1 <step> [-Fault] [-Rounds n] [-Stable] [-Raw]

  check      check the core and the product registry, with the company policy
  generate   generate alert rules, the export filter and the catalog page
  up         generate, then start the Collector, Weaver live-check and Prometheus
  send       send simulated telemetry (-Fault: battery voltage below the limit)
  findings   show the findings of Weaver per producer
  report     show the live-check report with the registry coverage
  export     compare the local file with the export file
  alerts     show the state of the generated alert rules in Prometheus
  infer      let Weaver draft a registry from the live stream
  change     diff and compatibility check of a proposed change (-Stable)
  emit       let Weaver send one conforming example of every signal
  package    package the registry for publishing
  mcp        how to use the MCP server
  down       stop the stack
  clean      stop the stack and remove the generated files
  all        run the main steps in order
"@
    }
}
