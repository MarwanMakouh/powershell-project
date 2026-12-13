BeforeAll {
    $repoRoot = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent
    # Only functions: dot-sourcing it changes nothing on this computer.
    . (Join-Path -Path $repoRoot -ChildPath 'lab\PSBarLab.Common.ps1')

    $now     = [datetime]'2026-12-13T12:00:00'
    $validId = [guid]'11111111-2222-3333-4444-555555555555'

    # A key as Get-KdsRootKey returns it (only the properties the check reads).
    function New-TestKey {
        param ($KeyId = $validId, $EffectiveTime = $now.AddHours(-10))
        [PSCustomObject]@{ KeyId = $KeyId; EffectiveTime = $EffectiveTime }
    }
}

Describe 'Select-LabUsableKdsRootKey (step 1 of New-PSBarLabGmsa.ps1)' {
    It 'finds no usable key in @($null), what @(Get-KdsRootKey) is without any key' {
        $usable = @(Select-LabUsableKdsRootKey -Key @($null) -Now $now)

        $usable.Count | Should -Be 0
    }

    It 'finds no usable key in an empty key object (no KeyId, no EffectiveTime)' {
        $usable = @(Select-LabUsableKdsRootKey -Key @([PSCustomObject]@{ KeyId = $null; EffectiveTime = $null }) -Now $now)

        $usable.Count | Should -Be 0
    }

    It 'finds no usable key with an empty GUID as KeyId' {
        $usable = @(Select-LabUsableKdsRootKey -Key @(New-TestKey -KeyId ([guid]::Empty)) -Now $now)

        $usable.Count | Should -Be 0
    }

    It 'finds no usable key without an EffectiveTime' {
        $usable = @(Select-LabUsableKdsRootKey -Key @(New-TestKey -EffectiveTime $null) -Now $now)

        $usable.Count | Should -Be 0
    }

    It 'finds no usable key that only becomes effective later' {
        $usable = @(Select-LabUsableKdsRootKey -Key @(New-TestKey -EffectiveTime $now.AddHours(2)) -Now $now)

        $usable.Count | Should -Be 0
    }

    It 'finds no usable key when Test-KdsRootKey says False, or fails' {
        @(Select-LabUsableKdsRootKey -Key @(New-TestKey) -Now $now -TestKey { param ($id) $false }).Count | Should -Be 0
        @(Select-LabUsableKdsRootKey -Key @(New-TestKey) -Now $now -TestKey { param ($id) throw 'Key does not exist' }).Count | Should -Be 0
    }

    It 'accepts a key with a KeyId, an EffectiveTime in the past and Test-KdsRootKey True' {
        $script:tested = @()
        $usable = @(Select-LabUsableKdsRootKey -Key @($null, (New-TestKey)) -Now $now -TestKey { param ($id) $script:tested += $id; $true })

        $usable.Count | Should -Be 1
        $usable[0].KeyId | Should -Be $validId
        $script:tested | Should -Be @($validId)
    }

    It 'accepts a key whose KeyId and EffectiveTime are text, as after remoting' {
        $usable = @(Select-LabUsableKdsRootKey -Key @(New-TestKey -KeyId $validId.ToString() -EffectiveTime '2026-12-13T02:00:00') -Now $now)

        $usable.Count | Should -Be 1
    }

    It 'still works when it is sent as text and rebuilt, as New-PSBarLabGmsa.ps1 does' {
        $rebuilt = [scriptblock]::Create(${function:Select-LabUsableKdsRootKey}.ToString())

        @(& $rebuilt -Key @($null) -Now $now).Count | Should -Be 0
        @(& $rebuilt -Key @(New-TestKey) -Now $now -TestKey { param ($id) $true }).Count | Should -Be 1
    }
}
