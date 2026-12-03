# Runs the pinned Weaver release in Docker, from the root of the repository.
# Example: .\weaver.ps1 registry check -r registry/product-1.0 --v2 -p policies/organization
docker run --rm -i -e HOME=/tmp -v "${PSScriptRoot}:/work" -w /work otel/weaver:v0.28.0 @args
exit $LASTEXITCODE
