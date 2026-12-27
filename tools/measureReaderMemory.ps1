# Run one verified read or rewrite request in a fresh process.
param(
    [Parameter(Mandatory = $true)][string]$Corpus,
    [int]$FileIndex = 1,
    [ValidateSet('metadata','first','all','region','rewrite','stream','copy')][string]$Mode = 'all',
    [ValidateSet('auto','matlab','native','mex')][string]$Backend = 'auto',
    [int]$Threads = 4,
    [int[]]$Region = @(),
    [string]$Matlab = 'matlab.exe',
    [string]$Output = ''
)
$ErrorActionPreference = 'Stop'
if (($Mode -eq 'region' -and $Region.Count -ne 6) -or
    ($Mode -ne 'region' -and $Region.Count -ne 0)) {
    throw 'Only region mode requires -Region image,row1,row2,column1,column2,level.'
}
$root = Split-Path -Parent $PSScriptRoot
$folder = Join-Path $root 'artifacts\reader-memory'
New-Item -ItemType Directory -Force -Path $folder | Out-Null
if ($Output -eq '') {
    $Output = Join-Path $folder ("{0}-{1}-{2}.json" -f $Mode, $Backend, [guid]::NewGuid())
} else {
    $Output = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Output)
}
if (Test-Path -LiteralPath $Output) { throw "Output already exists at $Output" }
$previous = $env:NFX_MEMORY_REQUEST
try {
    $env:NFX_MEMORY_REQUEST = @{
        Corpus = (Resolve-Path -LiteralPath $Corpus).Path
        FileIndex = $FileIndex
        Mode = $Mode.ToLowerInvariant()
        Backend = $Backend.ToLowerInvariant()
        Threads = $Threads
        Region = $Region
        Output = $Output
    } | ConvertTo-Json -Compress
    & $Matlab -wait -sd $root -batch "addpath(fullfile(pwd,'tests','performance')); measureReaderMemory"
    if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $Output)) {
        throw 'Isolated reader measurement failed.'
    }
    Write-Output "Checked measurement saved to $Output"
} finally {
    $env:NFX_MEMORY_REQUEST = $previous
}
