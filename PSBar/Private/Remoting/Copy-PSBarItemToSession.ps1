function Copy-PSBarItemToSession {
    <#
    .SYNOPSIS
        Copies files or folders from this computer to a remote session.

    .DESCRIPTION
        A thin wrapper around Copy-Item -ToSession. Install-PSBar uses it to
        push PSSQLite, PSBar and the catalog from the central host to an
        endpoint, so the endpoint never needs a second hop to fetch them.

        It exists so the unit tests can mock the copy: Copy-Item has dynamic
        parameters, and Pester still binds -ToSession to the real PSSession
        type for such a cmdlet, so a test session object is refused. This
        function has no dynamic parameters and mocks cleanly.

    .PARAMETER Session
        The open PSSession to copy to.

    .PARAMETER Path
        One or more local files or folders to copy.

    .PARAMETER Destination
        The path on the remote computer.

    .PARAMETER Recurse
        Copies the content of folders too.

    .EXAMPLE
        Copy-PSBarItemToSession -Session $session -Path 'C:\PSBar\PSBar\*' -Destination 'C:\ProgramData\PSBar\install\PSBar' -Recurse

        Copies the module files into the staging folder on the host of $session.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [System.Management.Automation.Runspaces.PSSession]$Session,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$Path,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Destination,

        [switch]$Recurse
    )

    Write-Verbose "Copying $($Path.Count) item(s) to ${Destination} on $($Session.ComputerName)."
    Copy-Item -ToSession $Session -Path $Path -Destination $Destination -Recurse:$Recurse -Force -ErrorAction Stop
}
