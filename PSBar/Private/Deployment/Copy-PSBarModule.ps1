function Copy-PSBarModule {
    <#
    .SYNOPSIS
        Installs this PSBar module for all users of this computer.

    .DESCRIPTION
        Copies the folder of the loaded PSBar module (with vendor\PSSQLite) to
        $env:ProgramFiles\WindowsPowerShell\Modules\PSBar\<version>, the module
        folder for all users of Windows PowerShell 5.1. A scheduled task that
        runs as SYSTEM or as the service account finds PSBar there with
        Import-Module PSBar, independent of the folder you develop in.

        Like Install-PSBar: everything is copied to <version>.new first and
        then moved into place, so a failed copy never leaves half a version
        that Import-Module would pick. An existing folder of the same version
        becomes <version>.bak during the move and is removed afterwards.

        Idempotent: when the installed folder has the same files with the same
        content (SHA256), nothing is copied ('Unchanged'). A changed file with
        the same version number (common during development) replaces the
        installed folder ('Updated'). Supports -WhatIf.

        Returns one object with Path, Version and Status (Installed, Updated
        or Unchanged).

    .EXAMPLE
        Copy-PSBarModule

        Installs the loaded PSBar module for all users.
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType([PSCustomObject])]
    param ()

    $source  = $script:PSBarModuleRoot
    $version = [string](Import-PowerShellDataFile -Path (Join-Path -Path $source -ChildPath 'PSBar.psd1') -ErrorAction Stop).ModuleVersion
    $target  = Join-Path -Path $env:ProgramFiles -ChildPath "WindowsPowerShell\Modules\PSBar\$version"
    $result  = [PSCustomObject]@{ Path = $target; Version = $version; Status = 'Unchanged' }

    # Relative path and SHA256 of every file, as one text: equal text, equal folder.
    $fingerprint = {
        param ($folder)
        $root = (Resolve-Path -LiteralPath $folder).ProviderPath.TrimEnd('\') + '\'
        @(Get-ChildItem -LiteralPath $folder -Recurse -File -Force | Sort-Object -Property FullName | ForEach-Object {
                '{0}|{1}' -f $_.FullName.Substring($root.Length).ToLowerInvariant(), (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
            }) -join "`n"
    }

    $sourceFull = (Resolve-Path -LiteralPath $source).ProviderPath.TrimEnd('\')
    if ((Test-Path -LiteralPath $target -PathType Container) -and ((Resolve-Path -LiteralPath $target).ProviderPath.TrimEnd('\') -eq $sourceFull)) {
        Write-Verbose "PSBar is loaded from $target itself."
        return $result
    }
    $exists = Test-Path -LiteralPath $target -PathType Container
    if ($exists -and ((& $fingerprint $source) -eq (& $fingerprint $target))) {
        Write-Verbose "PSBar $version in $target is up to date."
        return $result
    }

    $verb = 'Install'
    if ($exists) { $verb = 'Update' }
    if (-not $PSCmdlet.ShouldProcess($target, "$verb PSBar $version for all users")) { return }

    $staging = "$target.new"
    $backup  = "$target.bak"
    try {
        foreach ($leftover in @($staging, $backup)) {
            if (Test-Path -LiteralPath $leftover) { Remove-Item -LiteralPath $leftover -Recurse -Force -Confirm:$false -ErrorAction Stop }
        }
        $null = New-Item -Path $staging -ItemType Directory -Force -Confirm:$false -ErrorAction Stop
        Copy-Item -Path (Join-Path -Path $source -ChildPath '*') -Destination $staging -Recurse -Force -Confirm:$false -ErrorAction Stop
        if ($exists) { Move-Item -LiteralPath $target -Destination $backup -Confirm:$false -ErrorAction Stop }
        Move-Item -LiteralPath $staging -Destination $target -Confirm:$false -ErrorAction Stop
        if (Test-Path -LiteralPath $backup) { Remove-Item -LiteralPath $backup -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue }
    }
    catch {
        # Put the old version back when it was moved away already.
        if ((Test-Path -LiteralPath $backup) -and -not (Test-Path -LiteralPath $target)) {
            Move-Item -LiteralPath $backup -Destination $target -Confirm:$false -ErrorAction SilentlyContinue
        }
        Remove-Item -LiteralPath $staging -Recurse -Force -Confirm:$false -ErrorAction SilentlyContinue
        throw "Installing PSBar $version in $target failed: $($_.Exception.Message)"
    }

    $result.Status = 'Installed'
    if ($exists) { $result.Status = 'Updated' }
    Write-PSBarLog -Message "Copy-PSBarModule: $($result.Status) PSBar $version in $target." -Level Info
    $result
}
