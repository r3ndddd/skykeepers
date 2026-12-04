param([Parameter(Mandatory = $true)][string]$Luau)
$ErrorActionPreference = 'Stop'
$tests = @(
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/profile_core.luau'; Count = 17 },
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/service.luau'; Count = 12 },
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/service_concurrency.luau'; Count = 11 },
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/mock_failures.luau'; Count = 6 },
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/integrated_mock.luau'; Count = 17 },
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/integrated_failures.luau'; Count = 30 },
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/shutdown_coordinator.luau'; Count = 13 },
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/late_autosave_close.luau'; Count = 2 },
  @{ Path = 'SKYKEEPERS_STAGE_09/tests/hardening_integration.luau'; Count = 2 },
  @{ Path = 'SKYKEEPERS_STAGE_08/tests/economy.luau'; Count = 22 },
  @{ Path = 'SKYKEEPERS_STAGE_07/tests/stage07.luau'; Count = 23 },
  @{ Path = 'SKYKEEPERS_STAGE_06/tests/negative_gameplay.luau'; Count = 17 },
  @{ Path = 'SKYKEEPERS_LUAU_PIPELINE/run_tests.luau'; Count = 51; Stage04 = $true }
)
foreach ($test in $tests) {
  Write-Host "Running $($test.Path)"
  $output = @(& $Luau $test.Path 2>&1)
  $exitCode = $LASTEXITCODE
  $output | ForEach-Object { Write-Host $_ }
  if ($exitCode -ne 0) { throw "Luau exited $exitCode for $($test.Path)" }
  $passPattern = if ($test.Stage04) { '^\[STAGE04\]\[PASS\]' } else { '^PASS ' }
  $passCount = @($output | Where-Object { "$_" -match $passPattern }).Count
  if ($passCount -ne $test.Count -or @($output | Where-Object { "$_" -match '^(FAIL |\[STAGE04\]\[FAIL\])' }).Count -ne 0) {
    throw "Unexpected test output for $($test.Path): expected $($test.Count) PASS, got $passCount"
  }
}
Write-Host 'CI: 223 expected local checks passed. Historical suites use historical source files.'
