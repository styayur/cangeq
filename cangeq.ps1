#requires -Version 5.1
# Preferred CLI. Forward named switches and arrays to the same binder as the legacy CLI.
& (Join-Path $PSScriptRoot 'whinset.ps1') @args
exit $LASTEXITCODE
