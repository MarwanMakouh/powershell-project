function New-PSBarSupplier {
    <#
    .SYNOPSIS
        Creates a new supplier in the central catalog.

    .DESCRIPTION
        Adds a supplier to the Supplier table and returns it as a
        PSBar.Supplier object.

        Every parameter can come from the pipeline by property name, so a CSV
        file with the columns Name, Email, LeadTimeDays and ReviewDays can be
        imported with Import-Csv suppliers.csv | New-PSBarSupplier. A row that
        fails (for example a duplicate name) gives an error for that row; the
        other rows are still created.

        Only on the central host, and only for the role Manager.

    .PARAMETER Name
        Name of the supplier, 2 to 60 characters. Must be unique.

    .PARAMETER Email
        E-mail address for orders, for example orders@brouwerij.be. Optional.

    .PARAMETER LeadTimeDays
        Days between ordering and delivery, 0 to 60. Default: 0.

    .PARAMETER ReviewDays
        Days between two orders with this supplier, 1 to 60. Default: 7.

    .EXAMPLE
        New-PSBarSupplier -Name 'Brouwerij Het Anker' -Email 'orders@hetanker.be' -LeadTimeDays 2 -ReviewDays 7

        Creates one supplier.

    .EXAMPLE
        Import-Csv .\suppliers.csv | New-PSBarSupplier -WhatIf

        Shows which suppliers from the CSV file would be created.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Adds a Supplier row to the central database.

        LeadTimeDays and ReviewDays are used by Get-PSBarOrderProposal.

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true)]
    [OutputType('PSBar.Supplier')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipelineByPropertyName = $true)]
        [ValidateLength(2, 60)]
        [string]$Name,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [AllowEmptyString()]
        [ValidateScript({
                $value = $_
                if ([string]::IsNullOrEmpty($value)) { return $true }
                try {
                    $address = [System.Net.Mail.MailAddress]$value
                }
                catch {
                    throw "'$value' is not a valid e-mail address."
                }
                # MailAddress also accepts 'Name <address>'; only a plain address is allowed.
                if ($address.Address -ne $value) {
                    throw "'$value' is not a plain e-mail address. Use only name@domain."
                }
                return $true
            })]
        [string]$Email,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [ValidateRange(0, 60)]
        [int]$LeadTimeDays = 0,

        [Parameter(ValueFromPipelineByPropertyName = $true)]
        [ValidateRange(1, 60)]
        [int]$ReviewDays = 7
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'Suppliers are managed centrally.'
        Assert-PSBarPermission -Role Manager
    }

    process {
        if (-not $PSCmdlet.ShouldProcess($Name, 'Create supplier')) {
            return
        }

        $supplierId = [guid]::NewGuid().ToString()
        try {
            $null = Invoke-PSBarQuery -As NonQuery `
                -Query 'INSERT INTO Supplier (Id, Name, Email, LeadTimeDays, ReviewDays) VALUES (@Id, @Name, @Email, @LeadTimeDays, @ReviewDays);' `
                -SqlParameters @{
                    Id           = $supplierId
                    Name         = $Name
                    Email        = (ConvertTo-PSBarDbValue -Value $Email)
                    LeadTimeDays = $LeadTimeDays
                    ReviewDays   = $ReviewDays
                }
        }
        catch {
            # One failing row must not stop the rest of the pipeline.
            Write-Error -Message "Could not create supplier '$Name': $($_.Exception.Message)" -Category WriteError -TargetObject $Name
            return
        }

        Write-PSBarLog -Message "Created supplier '$Name' ($supplierId)." -Level Info
        Get-PSBarSupplier -Id $supplierId
    }
}
