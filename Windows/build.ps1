param(
    [ValidateSet("win-x64", "win-arm64")]
    [string]$Runtime = "win-x64",
    [ValidateSet("Debug", "Release")]
    [string]$Configuration = "Release"
)

$ErrorActionPreference = "Stop"
$Root = Split-Path -Parent $PSScriptRoot
$Solution = Join-Path $PSScriptRoot "Ration.Windows.sln"
$Project = Join-Path $PSScriptRoot "Ration.Windows.App\Ration.Windows.App.csproj"
$ArtifactRoot = Join-Path $PSScriptRoot "artifacts\$Runtime"
$PublishDirectory = Join-Path $ArtifactRoot "Ration"
$Archive = Join-Path $ArtifactRoot "Ration-$Runtime.zip"

Push-Location $Root
try {
    dotnet restore $Solution
    dotnet build $Solution -c $Configuration --no-restore --nologo

    if (Test-Path $ArtifactRoot) {
        Remove-Item $ArtifactRoot -Recurse -Force
    }
    New-Item $PublishDirectory -ItemType Directory -Force | Out-Null

    dotnet publish $Project `
        -c $Configuration `
        -r $Runtime `
        --self-contained true `
        -o $PublishDirectory `
        --nologo `
        -p:PublishSingleFile=true `
        -p:IncludeNativeLibrariesForSelfExtract=true `
        -p:PublishTrimmed=false `
        -p:DebugType=None `
        -p:DebugSymbols=false

    Compress-Archive -Path (Join-Path $PublishDirectory "*") -DestinationPath $Archive -Force
    $Hash = Get-FileHash $Archive -Algorithm SHA256
    Write-Host "Built $Archive"
    Write-Host "SHA-256 $($Hash.Hash.ToLowerInvariant())"
}
finally {
    Pop-Location
}
