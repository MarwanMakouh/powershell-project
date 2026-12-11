function Get-PSBarDesiredStateResource {
    <#
    .SYNOPSIS
        Returns the desired state resources, after checking their contract.

    .DESCRIPTION
        Every file in Private\DesiredState\Resources defines one function,
        named after the file, for example Get-PSBarModuleVersionResource. That
        function returns one hashtable, the resource, with this contract:

          Name       the name of the resource; the file is called
                     Get-PSBar<Name>Resource.ps1
          Severity   'Critical' (PSBar does not work right without it) or
                     'Warning' (PSBar works, but something is missing)
          SetRunsOn  'Host': Set runs on the bar location, like Get and Test.
                     'Central': Set runs on the central host, for a
                     correction that needs the central host, such as
                     Install-PSBar.
          Get        scriptblock, param ($Desired): reads the actual state
                     on the bar location and returns it as one object. It
                     does not change anything.
          Test       scriptblock, param ($Desired, $Actual): compares the
                     actual state of Get with the desired state and returns
                     $true (as desired) or $false (drift).
          Set        scriptblock, param ($Desired): corrects the drift.
          Report     scriptblock, param ($Desired, $Actual): returns
                     @{ Expected = '...'; Actual = '...' }, two short texts
                     for a report. $Actual can be $null when Get failed.

        $Desired is the object of Get-PSBarDesiredState. Get, and Set with
        SetRunsOn Host, run on the bar location through Invoke-Command, so on
        Windows PowerShell 5.1 and without the functions of this module:
        remoting sends them as text. A scriptblock that needs PSBar on the
        bar location imports the installed module there itself. Test and
        Report only compare and describe: they run on the central host
        (Get-PSBarDrift), where the desired and the actual state meet.

        A Get that cannot read the state, for example because the account has
        no right to see it, gives its object a property Unknown with the
        reason. Get-PSBarDrift then reports the resource as unknown instead
        of testing it: not being able to look is not the same as drift.

        A file that does not keep to the contract stops this function with
        an error that names the file: a broken resource must not be skipped
        without anybody noticing.

        Returns the resources sorted by Name.

    .PARAMETER Name
        Only the resources with these names. Default: all.

    .PARAMETER Path
        The folder with the resource files. Default:
        Private\DesiredState\Resources of this module.

    .EXAMPLE
        Get-PSBarDesiredStateResource | Format-Table Name, Severity, SetRunsOn

        Lists the resources.

    .EXAMPLE
        Get-PSBarDesiredStateResource -Name ModuleVersion, SchemaVersion

        Returns two resources.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param (
        [ValidateNotNullOrEmpty()]
        [string[]]$Name,

        [ValidateNotNullOrEmpty()]
        [string]$Path = (Join-Path -Path $script:PSBarModuleRoot -ChildPath 'Private\DesiredState\Resources')
    )

    $files = @(Get-ChildItem -Path $Path -Filter 'Get-PSBar*Resource.ps1' -File -ErrorAction Stop | Sort-Object -Property Name)
    $resources = foreach ($file in $files) {
        $functionName = $file.BaseName
        if (-not (Get-Command -Name $functionName -CommandType Function -ErrorAction SilentlyContinue)) {
            throw "The resource file $($file.Name) does not define the function $functionName."
        }
        $resource = & $functionName
        if (-not ($resource -is [hashtable])) {
            throw "$functionName ($($file.Name)) must return one hashtable."
        }

        $problems = New-Object -TypeName 'System.Collections.Generic.List[string]'
        $expectedName = $functionName -replace '^Get-PSBar', '' -replace 'Resource$', ''
        if ([string]$resource.Name -cne $expectedName) {
            $problems.Add("Name must be '$expectedName', after the file name, not '$($resource.Name)'")
        }
        if (@('Critical', 'Warning') -cnotcontains [string]$resource.Severity) {
            $problems.Add("Severity must be 'Critical' or 'Warning', not '$($resource.Severity)'")
        }
        if (@('Host', 'Central') -cnotcontains [string]$resource.SetRunsOn) {
            $problems.Add("SetRunsOn must be 'Host' or 'Central', not '$($resource.SetRunsOn)'")
        }
        foreach ($part in 'Get', 'Test', 'Set', 'Report') {
            if (-not ($resource[$part] -is [scriptblock])) {
                $problems.Add("$part must be a scriptblock")
            }
        }
        $known = @('Name', 'Severity', 'SetRunsOn', 'Get', 'Test', 'Set', 'Report')
        foreach ($key in @($resource.Keys | Where-Object { $known -notcontains $_ })) {
            $problems.Add("unknown key '$key'")
        }
        if ($problems.Count -gt 0) {
            throw "The resource in $($file.Name) does not keep to the contract: $($problems -join '; ')."
        }
        $resource
    }
    $resources = @($resources)

    $seen = @{}
    foreach ($resource in $resources) {
        if ($seen.ContainsKey($resource.Name)) { throw "Two resources have the name '$($resource.Name)'." }
        $seen[$resource.Name] = $true
    }

    if ($PSBoundParameters.ContainsKey('Name')) {
        foreach ($wanted in $Name) {
            if (-not $seen.ContainsKey($wanted)) {
                throw "There is no resource '$wanted'. Known resources: $(@($resources | ForEach-Object { $_.Name }) -join ', ')."
            }
        }
        $resources = @($resources | Where-Object { $Name -contains $_.Name })
    }
    $resources | Sort-Object -Property { $_.Name }
}
