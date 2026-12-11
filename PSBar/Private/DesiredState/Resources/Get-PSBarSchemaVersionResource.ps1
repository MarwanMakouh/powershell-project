function Get-PSBarSchemaVersionResource {
    <#
    .SYNOPSIS
        Desired state resource SchemaVersion: the database of the bar
        location has every migration of the module.

    .DESCRIPTION
        Severity Critical: with an older schema the catalog import and the
        synchronization fail on missing tables or columns.

          Get   reads the highest version in the table SchemaVersion of
                psbar.db in DataPath (expanded on the bar location). That
                needs SQLite, so it imports the installed PSBar there and
                queries inside the module. DatabaseExists is $false when the
                file is missing; Error holds the message when it cannot be
                read.
          Test  the version equals SchemaVersion of the desired state, the
                highest migration of the central host.
          Set   imports the installed PSBar on the bar location and runs
                Initialize-PSBarDatabase for that database: it creates it, or
                applies the missing migrations. That needs the new migration
                files, so the ModuleVersion resource must be right first.

        See Get-PSBarDesiredStateResource for the contract.

    .EXAMPLE
        $resource = Get-PSBarSchemaVersionResource
        Invoke-Command -ComputerName PSBAR-AFD1 -ScriptBlock $resource.Get -ArgumentList $desired

        Shows the schema version of the database of PSBAR-AFD1.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    @{
        Name      = 'SchemaVersion'
        Severity  = 'Critical'
        SetRunsOn = 'Host'

        Get       = {
            param ($Desired)
            $dataPath = [Environment]::ExpandEnvironmentVariables([string]$Desired.DataPath)
            $database = Join-Path -Path $dataPath -ChildPath 'psbar.db'
            $exists   = Test-Path -LiteralPath $database -PathType Leaf
            $version  = $null
            $problem  = ''
            if ($exists) {
                try {
                    $module  = Import-Module -Name PSBar -PassThru -ErrorAction Stop
                    $version = [int](& $module {
                            param ($path)
                            Invoke-PSBarQuery -DataSource $path -Query 'SELECT COALESCE(MAX(Version), 0) FROM SchemaVersion;' -As Scalar -ErrorAction Stop
                        } $database)
                }
                catch {
                    $version = $null
                    $problem = $_.Exception.Message
                }
            }
            New-Object -TypeName PSObject -Property @{
                DatabasePath   = $database
                DatabaseExists = $exists
                SchemaVersion  = $version
                Error          = $problem
            }
        }

        Test      = {
            param ($Desired, $Actual)
            ($null -ne $Actual.SchemaVersion) -and ([int]$Actual.SchemaVersion -eq [int]$Desired.SchemaVersion)
        }

        Set       = {
            param ($Desired)
            $dataPath = [Environment]::ExpandEnvironmentVariables([string]$Desired.DataPath)
            $database = Join-Path -Path $dataPath -ChildPath 'psbar.db'
            $module = Import-Module -Name PSBar -PassThru -ErrorAction Stop
            $null = & $module { param ($path) Initialize-PSBarDatabase -Path $path -ErrorAction Stop } $database
        }

        Report    = {
            param ($Desired, $Actual)
            $found = 'unknown'
            if ($null -ne $Actual) {
                if (-not $Actual.DatabaseExists) { $found = "no database ($($Actual.DatabasePath))" }
                elseif ($null -eq $Actual.SchemaVersion) { $found = "the database cannot be read: $($Actual.Error)" }
                else { $found = "schema version $($Actual.SchemaVersion)" }
            }
            @{ Expected = "schema version $($Desired.SchemaVersion)"; Actual = $found }
        }
    }
}
