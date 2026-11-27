param(
    [Parameter(Mandatory=$true)][string]$GameManaged,
    [Parameter(Mandatory=$true)][string]$CecilPath,
    [string]$DllPath = "$PSScriptRoot/bin/Release/net48/BuildHotbar.dll"
)
$ErrorActionPreference = 'Stop'
Add-Type -Path (Resolve-Path -LiteralPath $CecilPath)
$resolver = [Mono.Cecil.DefaultAssemblyResolver]::new()
$resolver.AddSearchDirectory((Resolve-Path -LiteralPath $GameManaged))
$reader = [Mono.Cecil.ReaderParameters]::new()
$reader.AssemblyResolver = $resolver
$plugin = [Mono.Cecil.AssemblyDefinition]::ReadAssembly((Resolve-Path -LiteralPath $DllPath), $reader)
$game = [Mono.Cecil.AssemblyDefinition]::ReadAssembly((Join-Path $GameManaged 'assembly_valheim.dll'), $reader)
$utils = [Mono.Cecil.AssemblyDefinition]::ReadAssembly((Join-Path $GameManaged 'assembly_utils.dll'), $reader)
$input = [Mono.Cecil.AssemblyDefinition]::ReadAssembly((Join-Path $GameManaged 'Unity.InputSystem.dll'), $reader)
try {
    # Validate the compiled signatures, including fields that optional UI paths use.
    $references = @($plugin.MainModule.GetMemberReferences() | Where-Object { $_.DeclaringType.Scope.Name -match '^assembly_' })
    $missing = @($references | ForEach-Object { if (!$_.Resolve()) { $_.FullName } })
    if ($missing.Count) { throw "Missing game API members:`n$($missing -join "`n")" }

    # Harmony and reflection targets are not direct compiled member references.
    $targets = @{
        KeyHints = @('UpdateHints')
        Player = @('TakeInput', 'UseHotbarItem')
        BuildUi = @('NavigationUpdate', 'UpdateTriggerNavigation')
        ZInput = @('GetButton', 'GetButtonDown', 'GetButtonUp', 'GetMouseScrollWheel', 'GetJoyRightStickX', 'GetJoyRightStickY', 'GetJoyLeftStickX', 'GetJoyLeftStickY')
    }
    foreach ($type in $targets.Keys) {
        $definition = @($game.MainModule.Types) + @($utils.MainModule.Types) | Where-Object Name -eq $type
        foreach ($method in $targets[$type]) {
            if (@($definition.Methods | Where-Object Name -eq $method).Count -ne 1) {
                throw "Missing or ambiguous patch target: $type.$method"
            }
        }
    }
    $navigation = $input.MainModule.Types | Where-Object FullName -eq 'UnityEngine.InputSystem.UI.InputSystemUIInputModule'
    if (@($navigation.Methods | Where-Object Name -eq 'ProcessNavigation').Count -ne 1) { throw 'InputSystem navigation patch target changed.' }
    "PASS: $($references.Count) compiled game references and 14 Harmony/reflection targets resolve against the installed game."
} finally {
    $plugin.Dispose()
    $game.Dispose()
    $utils.Dispose()
    $input.Dispose()
    $resolver.Dispose()
}
