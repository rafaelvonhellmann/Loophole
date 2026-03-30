[CmdletBinding()]
param(
    [switch]$Install,
    [switch]$Hook,
    [switch]$Tray,
    [switch]$Status,
    [switch]$Enable,
    [switch]$Disable,
    [ValidateSet("indefinite", "maxTurns")]
    [string]$Mode,
    [int]$MaxTurns,
    [string]$PromptTemplate,
    [switch]$ResetTurns,
    [string]$CodexDirectory,
    [string]$AppDirectory,
    [string]$ManagedBy = "loopndroll-win"
)

$ErrorActionPreference = "Stop"
$script:DefaultPromptTemplate = "Keep working on the task. Do not finish yet."
$script:ManagedByMarker = "-ManagedBy loopndroll-win"
$script:Utf8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:CliArguments = @{} + $PSBoundParameters

function Get-UtcTimestamp {
    [DateTime]::UtcNow.ToString("o")
}

function Test-MapKey {
    param(
        [System.Collections.IDictionary]$Map,
        [string]$Key
    )

    return $null -ne $Map -and $Map.Contains($Key)
}

function ConvertTo-Hashtable {
    param($InputObject)

    if ($null -eq $InputObject) {
        return $null
    }

    if ($InputObject -is [System.Collections.IDictionary]) {
        $table = [ordered]@{}
        foreach ($key in $InputObject.Keys) {
            $table[$key] = ConvertTo-Hashtable -InputObject $InputObject[$key]
        }
        return $table
    }

    if ($InputObject -is [System.Management.Automation.PSCustomObject]) {
        $table = [ordered]@{}
        foreach ($property in $InputObject.PSObject.Properties) {
            $table[$property.Name] = ConvertTo-Hashtable -InputObject $property.Value
        }
        return $table
    }

    if ($InputObject -is [System.Collections.IEnumerable] -and -not ($InputObject -is [string])) {
        $items = @()
        foreach ($item in $InputObject) {
            $items += ,(ConvertTo-Hashtable -InputObject $item)
        }
        return $items
    }

    return $InputObject
}

function New-DefaultState {
    return [ordered]@{
        config = [ordered]@{
            enabled = $false
            mode = "indefinite"
            maxTurns = 3
            promptTemplate = $script:DefaultPromptTemplate
        }
        runtime = [ordered]@{
            activationId = [guid]::NewGuid().Guid
            updatedAt = Get-UtcTimestamp
            perSessionRemainingTurns = [ordered]@{}
        }
    }
}

function Normalize-State {
    param($State)

    if (-not ($State -is [System.Collections.IDictionary])) {
        $State = New-DefaultState
    }

    if (-not (Test-MapKey -Map $State -Key "config") -or -not ($State["config"] -is [System.Collections.IDictionary])) {
        $State["config"] = [ordered]@{}
    }

    if (-not (Test-MapKey -Map $State -Key "runtime") -or -not ($State["runtime"] -is [System.Collections.IDictionary])) {
        $State["runtime"] = [ordered]@{}
    }

    $config = $State["config"]
    if (-not (Test-MapKey -Map $config -Key "enabled")) {
        $config["enabled"] = $false
    } else {
        $config["enabled"] = [bool]$config["enabled"]
    }

    if (-not (Test-MapKey -Map $config -Key "mode") -or (($config["mode"] -ne "indefinite") -and ($config["mode"] -ne "maxTurns"))) {
        $config["mode"] = "indefinite"
    } else {
        $config["mode"] = [string]$config["mode"]
    }

    if (-not (Test-MapKey -Map $config -Key "maxTurns") -or $null -eq $config["maxTurns"]) {
        $config["maxTurns"] = 3
    } else {
        $config["maxTurns"] = [int]$config["maxTurns"]
    }

    if (-not (Test-MapKey -Map $config -Key "promptTemplate") -or [string]::IsNullOrWhiteSpace([string]$config["promptTemplate"])) {
        $config["promptTemplate"] = $script:DefaultPromptTemplate
    } else {
        $config["promptTemplate"] = [string]$config["promptTemplate"]
    }

    $runtime = $State["runtime"]
    if (-not (Test-MapKey -Map $runtime -Key "activationId") -or [string]::IsNullOrWhiteSpace([string]$runtime["activationId"])) {
        $runtime["activationId"] = [guid]::NewGuid().Guid
    } else {
        $runtime["activationId"] = [string]$runtime["activationId"]
    }

    if (-not (Test-MapKey -Map $runtime -Key "updatedAt") -or [string]::IsNullOrWhiteSpace([string]$runtime["updatedAt"])) {
        $runtime["updatedAt"] = Get-UtcTimestamp
    } else {
        $runtime["updatedAt"] = [string]$runtime["updatedAt"]
    }

    if (-not (Test-MapKey -Map $runtime -Key "perSessionRemainingTurns") -or -not ($runtime["perSessionRemainingTurns"] -is [System.Collections.IDictionary])) {
        $runtime["perSessionRemainingTurns"] = [ordered]@{}
    } else {
        $runtime["perSessionRemainingTurns"] = ConvertTo-Hashtable -InputObject $runtime["perSessionRemainingTurns"]
    }

    return $State
}

function Get-SanitizedMaxTurns {
    param($Value)

    if ($null -eq $Value) {
        return 0
    }

    $parsedValue = [int]$Value
    if ($parsedValue -lt 0) {
        return 0
    }

    return $parsedValue
}

function Start-NewActivation {
    param([System.Collections.IDictionary]$State)

    $State["runtime"]["activationId"] = [guid]::NewGuid().Guid
    $State["runtime"]["updatedAt"] = Get-UtcTimestamp
    $State["runtime"]["perSessionRemainingTurns"] = [ordered]@{}
}

function Get-LoopndrollPaths {
    param(
        [string]$CodexDirectoryOverride,
        [string]$AppDirectoryOverride
    )

    $resolvedCodexDirectory = $CodexDirectoryOverride
    if ([string]::IsNullOrWhiteSpace($resolvedCodexDirectory)) {
        $resolvedCodexDirectory = Join-Path $env:USERPROFILE ".codex"
    }

    $resolvedAppDirectory = $AppDirectoryOverride
    if ([string]::IsNullOrWhiteSpace($resolvedAppDirectory)) {
        $roamingDirectory = $env:APPDATA
        if ([string]::IsNullOrWhiteSpace($roamingDirectory)) {
            $roamingDirectory = Join-Path $env:USERPROFILE "AppData\Roaming"
        }
        $resolvedAppDirectory = Join-Path $roamingDirectory "loopndroll-win"
    }

    $binDirectory = Join-Path $resolvedAppDirectory "bin"

    return [ordered]@{
        CodexDirectory = $resolvedCodexDirectory
        AppDirectory = $resolvedAppDirectory
        BinDirectory = $binDirectory
        CodexConfigPath = Join-Path $resolvedCodexDirectory "config.toml"
        CodexHooksPath = Join-Path $resolvedCodexDirectory "hooks.json"
        StatePath = Join-Path $resolvedAppDirectory "state.json"
        LockPath = Join-Path $resolvedAppDirectory "state.lock"
        ManagedScriptPath = Join-Path $binDirectory "loopndroll-win.ps1"
        ManagedTrayLauncherPath = Join-Path $binDirectory "run-loopndroll-win-tray.cmd"
    }
}

function Read-TextFile {
    param([string]$Path)

    if (-not (Test-Path -LiteralPath $Path)) {
        return $null
    }

    return [System.IO.File]::ReadAllText($Path)
}

function Write-Utf8File {
    param(
        [string]$Path,
        [string]$Content
    )

    $directory = Split-Path -Path $Path -Parent
    if (-not [string]::IsNullOrWhiteSpace($directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }

    [System.IO.File]::WriteAllText($Path, $Content, $script:Utf8NoBom)
}

function Ensure-FileContent {
    param(
        [string]$Path,
        [string]$Content
    )

    $currentContent = Read-TextFile -Path $Path
    if ($currentContent -eq $Content) {
        return $false
    }

    Write-Utf8File -Path $Path -Content $Content
    return $true
}

function Invoke-WithFileLock {
    param(
        [string]$LockPath,
        [scriptblock]$ScriptBlock
    )

    $directory = Split-Path -Path $LockPath -Parent
    if (-not [string]::IsNullOrWhiteSpace($directory)) {
        New-Item -ItemType Directory -Force -Path $directory | Out-Null
    }

    $deadline = [DateTime]::UtcNow.AddSeconds(10)
    $lockStream = $null

    while ($null -eq $lockStream) {
        try {
            $lockStream = [System.IO.File]::Open(
                $LockPath,
                [System.IO.FileMode]::OpenOrCreate,
                [System.IO.FileAccess]::ReadWrite,
                [System.IO.FileShare]::None
            )
        } catch [System.IO.IOException] {
            if ([DateTime]::UtcNow -ge $deadline) {
                throw
            }
            Start-Sleep -Milliseconds 50
        }
    }

    try {
        return & $ScriptBlock
    } finally {
        if ($null -ne $lockStream) {
            $lockStream.Dispose()
        }
    }
}

function Read-StateUnlocked {
    param($Paths)

    $rawState = Read-TextFile -Path $Paths["StatePath"]
    if ([string]::IsNullOrWhiteSpace($rawState)) {
        return New-DefaultState
    }

    try {
        $parsedState = ConvertFrom-Json -InputObject $rawState
        return Normalize-State -State (ConvertTo-Hashtable -InputObject $parsedState)
    } catch {
        return New-DefaultState
    }
}

function Write-StateUnlocked {
    param(
        $Paths,
        [System.Collections.IDictionary]$State
    )

    $normalizedState = Normalize-State -State $State
    $json = ($normalizedState | ConvertTo-Json -Depth 100)
    Write-Utf8File -Path $Paths["StatePath"] -Content ($json + "`r`n")
}

function Get-State {
    param($Paths)

    return Invoke-WithFileLock -LockPath $Paths["LockPath"] -ScriptBlock {
        Read-StateUnlocked -Paths $Paths
    }
}

function Invoke-WithStateMutation {
    param(
        $Paths,
        [scriptblock]$Mutation
    )

    return Invoke-WithFileLock -LockPath $Paths["LockPath"] -ScriptBlock {
        $state = Read-StateUnlocked -Paths $Paths
        $state = Normalize-State -State $state
        $beforeJson = $state | ConvertTo-Json -Depth 100 -Compress

        $result = & $Mutation $state
        $state = Normalize-State -State $state
        $afterJson = $state | ConvertTo-Json -Depth 100 -Compress

        if (($beforeJson -ne $afterJson) -or -not (Test-Path -LiteralPath $Paths["StatePath"])) {
            Write-StateUnlocked -Paths $Paths -State $state
        }

        return [ordered]@{
            State = $state
            Result = $result
        }
    }
}

function Get-SectionName {
    param([string]$Line)

    $trimmed = $Line.Trim()
    if ($trimmed.Length -lt 2) {
        return $null
    }

    if (-not $trimmed.StartsWith("[")) {
        return $null
    }

    if (-not $trimmed.EndsWith("]")) {
        return $null
    }

    return $trimmed.Substring(1, $trimmed.Length - 2)
}

function Test-IsCodexHooksSetting {
    param([string]$Line)

    $trimmed = $Line.Trim()
    if ($trimmed.StartsWith("#")) {
        return $false
    }

    return $trimmed.StartsWith("codex_hooks") -and $trimmed.Contains("=")
}

function Ensure-CodexHooksEnabledInToml {
    param([string]$InputText)

    $normalizedText = [string]$InputText
    $normalizedText = $normalizedText -replace "`r`n", "`n"
    $lines = [System.Collections.Generic.List[string]]::new()

    if ($normalizedText.Length -gt 0) {
        foreach ($line in [regex]::Split($normalizedText, "`n")) {
            $lines.Add($line)
        }
    }

    $featuresStartIndex = $null
    $featuresEndIndex = $lines.Count

    for ($index = 0; $index -lt $lines.Count; $index++) {
        $sectionName = Get-SectionName -Line $lines[$index]
        if ($null -eq $sectionName) {
            continue
        }

        if ($null -ne $featuresStartIndex) {
            $featuresEndIndex = $index
            if ($featuresStartIndex -lt $featuresEndIndex) {
                break
            }
        }

        if ($sectionName -eq "features") {
            $featuresStartIndex = $index
        }
    }

    if ($null -ne $featuresStartIndex) {
        $existingFlagIndex = $null
        for ($index = $featuresStartIndex + 1; $index -lt $featuresEndIndex; $index++) {
            if (Test-IsCodexHooksSetting -Line $lines[$index]) {
                $existingFlagIndex = $index
                break
            }
        }

        if ($null -ne $existingFlagIndex) {
            $lines[$existingFlagIndex] = "codex_hooks = true"
        } else {
            $lines.Insert($featuresEndIndex, "codex_hooks = true")
        }
    } else {
        if ($lines.Count -gt 0 -and $lines[$lines.Count - 1] -ne "") {
            $lines.Add("")
        }
        $lines.Add("[features]")
        $lines.Add("codex_hooks = true")
    }

    $output = [string]::Join("`r`n", $lines.ToArray())
    if (-not $output.EndsWith("`r`n")) {
        $output += "`r`n"
    }
    return $output
}

function Test-CodexHooksEnabled {
    param([string]$InputText)

    if ([string]::IsNullOrWhiteSpace($InputText)) {
        return $false
    }

    $currentSection = $null
    foreach ($line in [regex]::Split(($InputText -replace "`r`n", "`n"), "`n")) {
        $sectionName = Get-SectionName -Line $line
        if ($null -ne $sectionName) {
            $currentSection = $sectionName
            continue
        }

        if ($currentSection -ne "features") {
            continue
        }

        $trimmed = $line.Trim()
        if (-not $trimmed.StartsWith("codex_hooks")) {
            continue
        }

        return $trimmed.Contains("= true")
    }

    return $false
}

function Get-ManagedHookCommand {
    param($Paths)

    $powershellExe = Join-Path $env:SystemRoot "System32\WindowsPowerShell\v1.0\powershell.exe"
    if (-not (Test-Path -LiteralPath $powershellExe)) {
        $powershellExe = "powershell.exe"
    }

    return ('"{0}" -NoProfile -ExecutionPolicy Bypass -File "{1}" -Hook {2}' -f $powershellExe, $Paths["ManagedScriptPath"], $script:ManagedByMarker)
}

function Test-IsManagedHandler {
    param($Handler)

    if (-not ($Handler -is [System.Collections.IDictionary])) {
        return $false
    }

    if (($Handler["type"] -ne "command") -or $null -eq $Handler["command"]) {
        return $false
    }

    return ([string]$Handler["command"]).Contains($script:ManagedByMarker)
}

function Test-ManagedStopHookPresent {
    param([string]$HooksJson)

    if ([string]::IsNullOrWhiteSpace($HooksJson)) {
        return $false
    }

    try {
        $root = ConvertTo-Hashtable -InputObject (ConvertFrom-Json -InputObject $HooksJson)
    } catch {
        return $false
    }

    if (-not ($root -is [System.Collections.IDictionary])) {
        return $false
    }

    if (-not (Test-MapKey -Map $root -Key "hooks")) {
        return $false
    }

    $hooksObject = $root["hooks"]
    if (-not ($hooksObject -is [System.Collections.IDictionary])) {
        return $false
    }

    if (-not (Test-MapKey -Map $hooksObject -Key "Stop")) {
        return $false
    }

    foreach ($group in @($hooksObject["Stop"])) {
        if (-not ($group -is [System.Collections.IDictionary])) {
            continue
        }

        foreach ($handler in @($group["hooks"])) {
            if (Test-IsManagedHandler -Handler $handler) {
                return $true
            }
        }
    }

    return $false
}

function Merge-HooksJson {
    param(
        [string]$ExistingJson,
        $Paths
    )

    $replacedMalformedInput = $false
    if ([string]::IsNullOrWhiteSpace($ExistingJson)) {
        $root = [ordered]@{}
    } else {
        try {
            $root = ConvertTo-Hashtable -InputObject (ConvertFrom-Json -InputObject $ExistingJson)
        } catch {
            $replacedMalformedInput = $true
            $root = [ordered]@{}
        }
    }

    if (-not ($root -is [System.Collections.IDictionary])) {
        $root = [ordered]@{}
    }

    if (-not (Test-MapKey -Map $root -Key "hooks") -or -not ($root["hooks"] -is [System.Collections.IDictionary])) {
        $root["hooks"] = [ordered]@{}
    }

    $hooksObject = $root["hooks"]
    $existingStopGroups = @()
    if ((Test-MapKey -Map $hooksObject -Key "Stop") -and $null -ne $hooksObject["Stop"]) {
        $existingStopGroups = @($hooksObject["Stop"])
    }

    $updatedStopGroups = @()
    $hasUpdatedManagedHook = $false
    $desiredCommand = Get-ManagedHookCommand -Paths $Paths

    foreach ($group in $existingStopGroups) {
        if (-not ($group -is [System.Collections.IDictionary])) {
            $updatedStopGroups += ,$group
            continue
        }

        $updatedGroup = ConvertTo-Hashtable -InputObject $group
        $handlers = @()
        if (Test-MapKey -Map $updatedGroup -Key "hooks") {
            $handlers = @($updatedGroup["hooks"])
        }

        $updatedHandlers = @()
        foreach ($handler in $handlers) {
            if (-not ($handler -is [System.Collections.IDictionary])) {
                $updatedHandlers += ,$handler
                continue
            }

            $updatedHandler = ConvertTo-Hashtable -InputObject $handler
            if (Test-IsManagedHandler -Handler $updatedHandler) {
                if ($hasUpdatedManagedHook) {
                    continue
                }

                $updatedHandler["type"] = "command"
                $updatedHandler["command"] = $desiredCommand
                $updatedHandler["timeout"] = 30
                $updatedHandler["statusMessage"] = "Loopndroll Win is deciding whether Codex should continue"
                $hasUpdatedManagedHook = $true
            }

            $updatedHandlers += ,$updatedHandler
        }

        $updatedGroup["hooks"] = $updatedHandlers
        if ($updatedHandlers.Count -gt 0) {
            $updatedStopGroups += ,$updatedGroup
        }
    }

    if (-not $hasUpdatedManagedHook) {
        $updatedStopGroups += ,([ordered]@{
            hooks = @(
                [ordered]@{
                    type = "command"
                    command = $desiredCommand
                    timeout = 30
                    statusMessage = "Loopndroll Win is deciding whether Codex should continue"
                }
            )
        })
    }

    $hooksObject["Stop"] = $updatedStopGroups
    $root["hooks"] = $hooksObject

    $mergedJson = ($root | ConvertTo-Json -Depth 100)
    $didChange = (($ExistingJson -replace "`r`n", "`n") -ne ($mergedJson -replace "`r`n", "`n")) -or $replacedMalformedInput

    return [ordered]@{
        Json = $mergedJson + "`r`n"
        DidChange = $didChange
        ReplacedMalformedInput = $replacedMalformedInput
    }
}

function Ensure-ConfigInstalled {
    param($Paths)

    $currentConfig = Read-TextFile -Path $Paths["CodexConfigPath"]
    if ($null -eq $currentConfig) {
        $currentConfig = ""
    }

    $updatedConfig = Ensure-CodexHooksEnabledInToml -InputText $currentConfig
    return Ensure-FileContent -Path $Paths["CodexConfigPath"] -Content $updatedConfig
}

function Ensure-HooksInstalled {
    param($Paths)

    $currentHooks = Read-TextFile -Path $Paths["CodexHooksPath"]
    $mergeResult = Merge-HooksJson -ExistingJson $currentHooks -Paths $Paths
    if ($mergeResult["DidChange"]) {
        Write-Utf8File -Path $Paths["CodexHooksPath"] -Content $mergeResult["Json"]
    }

    return $mergeResult
}

function Ensure-StateExists {
    param($Paths)

    $fileExisted = Test-Path -LiteralPath $Paths["StatePath"]
    Invoke-WithStateMutation -Paths $Paths -Mutation {
        param($State)
        $State["runtime"]["updatedAt"] = Get-UtcTimestamp
        return $null
    } | Out-Null
    return -not $fileExisted
}

function Get-SourceScriptPath {
    if ([string]::IsNullOrWhiteSpace($PSCommandPath)) {
        throw "This script must be run from a file."
    }

    return [System.IO.Path]::GetFullPath($PSCommandPath)
}

function Install-ManagedScript {
    param($Paths)

    $sourcePath = Get-SourceScriptPath
    $destinationPath = [System.IO.Path]::GetFullPath($Paths["ManagedScriptPath"])

    if ($sourcePath.ToLowerInvariant() -eq $destinationPath.ToLowerInvariant()) {
        return $false
    }

    New-Item -ItemType Directory -Force -Path $Paths["BinDirectory"] | Out-Null
    Copy-Item -LiteralPath $sourcePath -Destination $destinationPath -Force
    return $true
}

function Ensure-ManagedTrayLauncher {
    param($Paths)

    $launcherContent = @"
@echo off
start "" "powershell.exe" -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -STA -File "$($Paths["ManagedScriptPath"])" -Tray
"@

    return Ensure-FileContent -Path $Paths["ManagedTrayLauncherPath"] -Content ($launcherContent + "`r`n")
}

function Get-InstallationHealth {
    param($Paths)

    $issues = @()

    if (-not (Test-Path -LiteralPath $Paths["ManagedScriptPath"])) {
        $issues += "Managed hook script is missing."
    }

    $configContents = Read-TextFile -Path $Paths["CodexConfigPath"]
    if (-not (Test-CodexHooksEnabled -InputText $configContents)) {
        $issues += "$($Paths["CodexConfigPath"]) does not enable features.codex_hooks."
    }

    $hooksContents = Read-TextFile -Path $Paths["CodexHooksPath"]
    if (-not (Test-ManagedStopHookPresent -HooksJson $hooksContents)) {
        $issues += "$($Paths["CodexHooksPath"]) does not contain the Loopndroll Win Stop hook."
    }

    if (-not (Test-Path -LiteralPath $Paths["StatePath"])) {
        $issues += "Loopndroll Win state.json is missing."
    }

    return [ordered]@{
        isHealthy = ($issues.Count -eq 0)
        issues = $issues
    }
}

function Install-LoopndrollWin {
    param($Paths)

    New-Item -ItemType Directory -Force -Path $Paths["CodexDirectory"] | Out-Null
    New-Item -ItemType Directory -Force -Path $Paths["AppDirectory"] | Out-Null
    New-Item -ItemType Directory -Force -Path $Paths["BinDirectory"] | Out-Null

    $didUpdateExecutable = Install-ManagedScript -Paths $Paths
    $didUpdateLauncher = Ensure-ManagedTrayLauncher -Paths $Paths
    $didUpdateConfig = Ensure-ConfigInstalled -Paths $Paths
    $hooksResult = Ensure-HooksInstalled -Paths $Paths
    $didCreateState = Ensure-StateExists -Paths $Paths
    $health = Get-InstallationHealth -Paths $Paths

    return [ordered]@{
        didUpdateExecutable = $didUpdateExecutable
        didUpdateLauncher = $didUpdateLauncher
        didUpdateConfig = $didUpdateConfig
        didUpdateHooks = $hooksResult["DidChange"]
        didCreateState = $didCreateState
        replacedMalformedHooks = $hooksResult["ReplacedMalformedInput"]
        health = $health
    }
}

function Render-PromptTemplate {
    param(
        [string]$Template,
        [string]$SessionId,
        [string]$Cwd,
        $RemainingTurns
    )

    $rendered = [string]$Template
    $remainingTurnsText = ""
    if ($null -ne $RemainingTurns) {
        $remainingTurnsText = [string]$RemainingTurns
    }

    $rendered = $rendered.Replace("{{session_id}}", [string]$SessionId)
    $rendered = $rendered.Replace("{{cwd}}", [string]$Cwd)
    $rendered = $rendered.Replace("{{remaining_turns}}", $remainingTurnsText)
    $rendered = $rendered.Trim()

    if ([string]::IsNullOrWhiteSpace($rendered)) {
        return $script:DefaultPromptTemplate
    }

    return $rendered
}

function Get-RemainingTurnsForSession {
    param(
        [System.Collections.IDictionary]$TurnsMap,
        [string]$SessionId
    )

    if ($null -eq $TurnsMap -or [string]::IsNullOrWhiteSpace($SessionId)) {
        return $null
    }

    if ($TurnsMap.Contains($SessionId)) {
        return [int]$TurnsMap[$SessionId]
    }

    return $null
}

function Get-LoopDecision {
    param(
        $InputPayload,
        [System.Collections.IDictionary]$State
    )

    if ($null -eq $InputPayload) {
        return $null
    }

    $hookEventName = [string]$InputPayload.hook_event_name
    if (-not [string]::IsNullOrWhiteSpace($hookEventName) -and $hookEventName -ne "Stop") {
        return $null
    }

    if (-not [bool]$State["config"]["enabled"]) {
        return $null
    }

    $sessionId = [string]$InputPayload.session_id
    if ([string]::IsNullOrWhiteSpace($sessionId)) {
        return $null
    }

    $cwd = [string]$InputPayload.cwd
    $turnsMap = $State["runtime"]["perSessionRemainingTurns"]

    if ($State["config"]["mode"] -eq "indefinite") {
        $remainingTurns = Get-RemainingTurnsForSession -TurnsMap $turnsMap -SessionId $sessionId
        return [ordered]@{
            decision = "block"
            reason = Render-PromptTemplate -Template $State["config"]["promptTemplate"] -SessionId $sessionId -Cwd $cwd -RemainingTurns $remainingTurns
        }
    }

    $remainingTurns = Get-RemainingTurnsForSession -TurnsMap $turnsMap -SessionId $sessionId
    if ($null -eq $remainingTurns) {
        $remainingTurns = Get-SanitizedMaxTurns -Value $State["config"]["maxTurns"]
    }

    if ($remainingTurns -le 0) {
        return $null
    }

    $nextRemainingTurns = $remainingTurns - 1
    $turnsMap[$sessionId] = $nextRemainingTurns
    $State["runtime"]["updatedAt"] = Get-UtcTimestamp

    return [ordered]@{
        decision = "block"
        reason = Render-PromptTemplate -Template $State["config"]["promptTemplate"] -SessionId $sessionId -Cwd $cwd -RemainingTurns $nextRemainingTurns
    }
}

function Invoke-HookMode {
    param($Paths)

    try {
        $stdinData = [Console]::In.ReadToEnd()
        if ([string]::IsNullOrWhiteSpace($stdinData)) {
            return
        }

        $payload = ConvertFrom-Json -InputObject $stdinData
        $mutationResult = Invoke-WithStateMutation -Paths $Paths -Mutation {
            param($State)
            Get-LoopDecision -InputPayload $payload -State $State
        }

        if ($null -ne $mutationResult["Result"]) {
            [Console]::Out.Write(($mutationResult["Result"] | ConvertTo-Json -Compress))
        }
    } catch {
        return
    }
}

function Update-LoopStateFromParameters {
    param($Paths)

    $hasChanges = $Enable -or $Disable -or $ResetTurns -or ($script:CliArguments.ContainsKey("Mode")) -or ($script:CliArguments.ContainsKey("MaxTurns")) -or ($script:CliArguments.ContainsKey("PromptTemplate"))
    if (-not $hasChanges) {
        return $null
    }

    return Invoke-WithStateMutation -Paths $Paths -Mutation {
        param($State)

        $shouldStartNewActivation = $false
        $config = $State["config"]

        if ($Enable -and -not [bool]$config["enabled"]) {
            $config["enabled"] = $true
            $shouldStartNewActivation = $true
        }

        if ($Disable -and [bool]$config["enabled"]) {
            $config["enabled"] = $false
            $shouldStartNewActivation = $true
        }

        if ($script:CliArguments.ContainsKey("Mode")) {
            if ([string]$config["mode"] -ne $Mode) {
                $config["mode"] = $Mode
                $shouldStartNewActivation = $true
            }
        }

        if ($script:CliArguments.ContainsKey("MaxTurns")) {
            $sanitizedMaxTurns = Get-SanitizedMaxTurns -Value $MaxTurns
            if ([int]$config["maxTurns"] -ne $sanitizedMaxTurns) {
                $config["maxTurns"] = $sanitizedMaxTurns
                $shouldStartNewActivation = $true
            }
        }

        if ($script:CliArguments.ContainsKey("PromptTemplate")) {
            $nextPromptTemplate = [string]$PromptTemplate
            if ([string]::IsNullOrWhiteSpace($nextPromptTemplate)) {
                $nextPromptTemplate = $script:DefaultPromptTemplate
            }
            if ([string]$config["promptTemplate"] -ne $nextPromptTemplate) {
                $config["promptTemplate"] = $nextPromptTemplate
                $State["runtime"]["updatedAt"] = Get-UtcTimestamp
            }
        }

        if ($ResetTurns) {
            $shouldStartNewActivation = $true
        }

        if (($config["mode"] -eq "maxTurns") -and $null -eq $config["maxTurns"]) {
            $config["maxTurns"] = 3
        }

        if ($shouldStartNewActivation) {
            Start-NewActivation -State $State
        }

        return $null
    }
}

function Get-StatusSummary {
    param($Paths)

    $state = Get-State -Paths $Paths
    $health = Get-InstallationHealth -Paths $Paths
    $trackedSessions = @($state["runtime"]["perSessionRemainingTurns"].Keys).Count

    return [ordered]@{
        enabled = [bool]$state["config"]["enabled"]
        mode = [string]$state["config"]["mode"]
        maxTurns = [int]$state["config"]["maxTurns"]
        promptTemplate = [string]$state["config"]["promptTemplate"]
        trackedSessions = $trackedSessions
        activationId = [string]$state["runtime"]["activationId"]
        updatedAt = [string]$state["runtime"]["updatedAt"]
        codexDirectory = $Paths["CodexDirectory"]
        appDirectory = $Paths["AppDirectory"]
        managedScriptPath = $Paths["ManagedScriptPath"]
        health = $health
    }
}

function Write-StatusSummary {
    param($Paths)

    $summary = Get-StatusSummary -Paths $Paths
    Write-Output ("Enabled      : {0}" -f $summary["enabled"])
    Write-Output ("Mode         : {0}" -f $summary["mode"])
    Write-Output ("Max Turns    : {0}" -f $summary["maxTurns"])
    Write-Output ("Tracked      : {0}" -f $summary["trackedSessions"])
    Write-Output ("Prompt       : {0}" -f $summary["promptTemplate"])
    Write-Output ("Activation   : {0}" -f $summary["activationId"])
    Write-Output ("Updated At   : {0}" -f $summary["updatedAt"])
    Write-Output ("Codex Dir    : {0}" -f $summary["codexDirectory"])
    Write-Output ("App Dir      : {0}" -f $summary["appDirectory"])
    Write-Output ("Managed Hook : {0}" -f $summary["managedScriptPath"])
    Write-Output ("Healthy      : {0}" -f $summary["health"]["isHealthy"])
    if (-not $summary["health"]["isHealthy"]) {
        foreach ($issue in $summary["health"]["issues"]) {
            Write-Output ("Issue        : {0}" -f $issue)
        }
    }
}

function Get-NotifyIconText {
    param($Paths)

    $summary = Get-StatusSummary -Paths $Paths
    $label = "Loopndroll Win: Off"
    if ($summary["enabled"]) {
        if ($summary["mode"] -eq "maxTurns") {
            $label = "Loopndroll Win: On ({0} turns)" -f $summary["maxTurns"]
        } else {
            $label = "Loopndroll Win: On (indefinite)"
        }
    }

    if ($label.Length -gt 63) {
        return $label.Substring(0, 63)
    }

    return $label
}

function Show-BalloonTip {
    param(
        $NotifyIcon,
        [string]$Title,
        [string]$Text
    )

    $NotifyIcon.BalloonTipTitle = $Title
    $NotifyIcon.BalloonTipText = $Text
    $NotifyIcon.ShowBalloonTip(2000)
}

function Start-LoopndrollTray {
    param($Paths)

    Add-Type -AssemblyName System.Windows.Forms
    Add-Type -AssemblyName System.Drawing
    Add-Type -AssemblyName Microsoft.VisualBasic

    $appContext = New-Object System.Windows.Forms.ApplicationContext
    $notifyIcon = New-Object System.Windows.Forms.NotifyIcon
    $notifyIcon.Icon = [System.Drawing.SystemIcons]::Application
    $notifyIcon.Visible = $true

    $menu = New-Object System.Windows.Forms.ContextMenuStrip
    $titleItem = New-Object System.Windows.Forms.ToolStripMenuItem("Loopndroll Win")
    $titleItem.Enabled = $false

    $enabledItem = New-Object System.Windows.Forms.ToolStripMenuItem("Enabled")
    $enabledItem.CheckOnClick = $true
    $indefiniteItem = New-Object System.Windows.Forms.ToolStripMenuItem("Mode: Indefinite")
    $maxTurnsItem = New-Object System.Windows.Forms.ToolStripMenuItem("Mode: Max Turns")
    $setMaxTurnsItem = New-Object System.Windows.Forms.ToolStripMenuItem("Set Max Turns...")
    $editPromptItem = New-Object System.Windows.Forms.ToolStripMenuItem("Edit Prompt...")
    $resetTurnsItem = New-Object System.Windows.Forms.ToolStripMenuItem("Reset Session Budgets")
    $repairItem = New-Object System.Windows.Forms.ToolStripMenuItem("Repair Install")
    $openFolderItem = New-Object System.Windows.Forms.ToolStripMenuItem("Open App Folder")
    $statusItem = New-Object System.Windows.Forms.ToolStripMenuItem("")
    $statusItem.Enabled = $false
    $quitItem = New-Object System.Windows.Forms.ToolStripMenuItem("Quit")
    $separator1 = New-Object System.Windows.Forms.ToolStripSeparator
    $separator2 = New-Object System.Windows.Forms.ToolStripSeparator

    [void]$menu.Items.Add($titleItem)
    [void]$menu.Items.Add($enabledItem)
    [void]$menu.Items.Add($indefiniteItem)
    [void]$menu.Items.Add($maxTurnsItem)
    [void]$menu.Items.Add($setMaxTurnsItem)
    [void]$menu.Items.Add($editPromptItem)
    [void]$menu.Items.Add($resetTurnsItem)
    [void]$menu.Items.Add($separator1)
    [void]$menu.Items.Add($repairItem)
    [void]$menu.Items.Add($openFolderItem)
    [void]$menu.Items.Add($statusItem)
    [void]$menu.Items.Add($separator2)
    [void]$menu.Items.Add($quitItem)

    $notifyIcon.ContextMenuStrip = $menu

    $refreshMenu = {
        $summary = Get-StatusSummary -Paths $Paths
        $enabledItem.Checked = [bool]$summary["enabled"]
        $indefiniteItem.Checked = ([string]$summary["mode"] -eq "indefinite")
        $maxTurnsItem.Checked = ([string]$summary["mode"] -eq "maxTurns")
        $statusItem.Text = "Status: {0}, max {1}, tracked {2}" -f (
            $(if ($summary["enabled"]) { "On" } else { "Off" }),
            $summary["maxTurns"],
            $summary["trackedSessions"]
        )
        $notifyIcon.Text = Get-NotifyIconText -Paths $Paths
    }

    $enabledItem.add_Click({
        $summary = Get-StatusSummary -Paths $Paths
        if ($summary["enabled"]) {
            & $PSCommandPath -Disable -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
            Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Looping disabled."
        } else {
            & $PSCommandPath -Enable -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
            Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Looping enabled."
        }
        & $refreshMenu
    })

    $indefiniteItem.add_Click({
        & $PSCommandPath -Mode indefinite -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
        Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Mode set to indefinite."
        & $refreshMenu
    })

    $maxTurnsItem.add_Click({
        & $PSCommandPath -Mode maxTurns -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
        Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Mode set to max turns."
        & $refreshMenu
    })

    $setMaxTurnsItem.add_Click({
        $summary = Get-StatusSummary -Paths $Paths
        $value = [Microsoft.VisualBasic.Interaction]::InputBox(
            "Set the per-thread turn budget.",
            "Loopndroll Win",
            [string]$summary["maxTurns"]
        )

        if ([string]::IsNullOrWhiteSpace($value)) {
            return
        }

        $parsedValue = 0
        if (-not [int]::TryParse($value, [ref]$parsedValue)) {
            Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Max turns must be a whole number."
            return
        }

        & $PSCommandPath -Mode maxTurns -MaxTurns $parsedValue -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
        Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text ("Max turns set to {0}." -f $parsedValue)
        & $refreshMenu
    })

    $editPromptItem.add_Click({
        $summary = Get-StatusSummary -Paths $Paths
        $value = [Microsoft.VisualBasic.Interaction]::InputBox(
            "Edit the Stop-hook prompt. You can use {{session_id}}, {{cwd}}, and {{remaining_turns}}.",
            "Loopndroll Win",
            [string]$summary["promptTemplate"]
        )

        if ([string]::IsNullOrWhiteSpace($value)) {
            return
        }

        & $PSCommandPath -PromptTemplate $value -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
        Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Prompt updated."
        & $refreshMenu
    })

    $resetTurnsItem.add_Click({
        & $PSCommandPath -ResetTurns -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
        Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Per-session budgets reset."
        & $refreshMenu
    })

    $repairItem.add_Click({
        & $PSCommandPath -Install -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
        Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Install repaired."
        & $refreshMenu
    })

    $openFolderItem.add_Click({
        Start-Process explorer.exe $Paths["AppDirectory"] | Out-Null
    })

    $notifyIcon.add_DoubleClick({
        if ($enabledItem.Checked) {
            & $PSCommandPath -Disable -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
            Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Looping disabled."
        } else {
            & $PSCommandPath -Enable -CodexDirectory $Paths["CodexDirectory"] -AppDirectory $Paths["AppDirectory"] | Out-Null
            Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Looping enabled."
        }
        & $refreshMenu
    })

    $menu.add_Opening({
        & $refreshMenu
    })

    $quitItem.add_Click({
        $notifyIcon.Visible = $false
        $notifyIcon.Dispose()
        $appContext.ExitThread()
    })

    & $refreshMenu
    Show-BalloonTip -NotifyIcon $notifyIcon -Title "Loopndroll Win" -Text "Tray controller is running."
    [System.Windows.Forms.Application]::Run($appContext)
}

$paths = Get-LoopndrollPaths -CodexDirectoryOverride $CodexDirectory -AppDirectoryOverride $AppDirectory

if ($Hook) {
    Invoke-HookMode -Paths $paths
    exit 0
}

if ($Install) {
    Install-LoopndrollWin -Paths $paths | Out-Null
}

$null = Update-LoopStateFromParameters -Paths $paths

if ($Tray) {
    Start-LoopndrollTray -Paths $paths
    exit 0
}

if ($Status -or (-not $Install -and -not $Enable -and -not $Disable -and -not $ResetTurns -and -not $PSBoundParameters.ContainsKey("Mode") -and -not $PSBoundParameters.ContainsKey("MaxTurns") -and -not $PSBoundParameters.ContainsKey("PromptTemplate"))) {
    Write-StatusSummary -Paths $paths
}
