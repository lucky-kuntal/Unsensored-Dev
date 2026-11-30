<#
.SYNOPSIS
Toggles NVIDIA CUDA 12 bundling in pubspec.yaml for Windows release builds.
.DESCRIPTION
llamadart's `windows-x64-cuda12` sidecar is ~728.4 MB and provides cuBLAS/CUDA 12
acceleration alongside Vulkan and CPU. Because pulling 728 MB during routine local
`flutter test` runs slows developer iteration, `windows-x64` defaults to `[vulkan, cpu]`
and CI / release maintainers enable `[cuda, vulkan, cpu]` cleanly with this script.
#>
param(
  [ValidateSet('enable', 'disable')]
  [string]$Mode = 'enable'
)

$ErrorActionPreference = 'Stop'
$pubspecPath = Join-Path $PSScriptRoot '..\pubspec.yaml'
$content = Get-Content $pubspecPath -Raw

if ($Mode -eq 'enable') {
  $updated = $content -replace 'windows-x64:\s*\[vulkan,\s*cpu\]', 'windows-x64: [cuda, vulkan, cpu]'
  Write-Host 'Enabled Windows CUDA 12 sidecar in pubspec.yaml ([cuda, vulkan, cpu]).'
} else {
  $updated = $content -replace 'windows-x64:\s*\[cuda,\s*vulkan,\s*cpu\]', 'windows-x64: [vulkan, cpu]'
  Write-Host 'Switched Windows backend profile back to lightweight [vulkan, cpu].'
}

if ($updated -ne $content) {
  Set-Content -Path $pubspecPath -Value $updated -NoNewline -Encoding UTF8
}
