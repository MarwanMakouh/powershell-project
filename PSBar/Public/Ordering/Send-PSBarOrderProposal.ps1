function Send-PSBarOrderProposal {
    <#
    .SYNOPSIS
        Mails an order proposal to the person responsible, or to the suppliers.

    .DESCRIPTION
        Runs on the central host and needs the Manager role. Takes the
        PSBar.OrderLine objects of Get-PSBarOrderProposal through the
        pipeline.

        By default: one mail to Mail.To in the configuration (the person
        responsible for orders). The body has one HTML table per supplier;
        the attachment is the Excel workbook of Export-PSBarOrderProposal,
        made in a temporary folder that is removed afterwards. When
        ImportExcel is not installed, the attachments are the CSV files
        instead, with a warning.

        With -ToSupplier: one mail per supplier, to the mail address of that
        supplier, with only its own lines (OrderQuantity above 0) and its own
        workbook. A supplier without a mail address is skipped with an error.

        Why the mail goes to the person responsible by default: the proposal
        is a calculation, and its input can be wrong (a delivery that was not
        registered, a counting error, a product without consumption data). A
        mail to a supplier is an order to another company that cannot be
        taken back. So a person checks the proposal first, and only an
        explicit -ToSupplier sends orders out. That is also why the function
        has ConfirmImpact High: with -ToSupplier it asks for confirmation per
        supplier, unless -Confirm:$false is given. The mail to the person
        responsible stays inside the organization and asks nothing (only
        with -Confirm).

        Without lines no mail is sent: only a warning. Supports -WhatIf and
        -Confirm. How the mail leaves (SMTP, or an .eml file with
        PickupDirectory) is set in Mail in the configuration; see
        Send-PSBarMail.

        Returns the PSBar.MailResult object of every mail.

    .PARAMETER InputObject
        The PSBar.OrderLine objects of Get-PSBarOrderProposal.

    .PARAMETER ToSupplier
        Send one mail per supplier to the supplier itself, instead of one mail
        to the person responsible. Asks for confirmation per supplier.

    .PARAMETER Credential
        Account for the SMTP server, asked with Get-Credential. Not needed
        with Mail.DeliveryMethod 'PickupDirectory'.

    .EXAMPLE
        Get-PSBarOrderProposal | Send-PSBarOrderProposal

        Mails today's proposal, with the Excel workbook, to the person
        responsible for orders.

    .EXAMPLE
        Get-PSBarOrderProposal -Supplier 'Brouwerij*' | Send-PSBarOrderProposal -ToSupplier -Credential (Get-Credential)

        Mails each brewery its own order, after confirmation per brewery.

    .NOTES
        Role:     Manager.
        Runs on:  The central host.
        Changes:  Sends mail, or writes .eml files with
                  Mail.DeliveryMethod PickupDirectory.

        With PickupDirectory no SMTP server is needed: the mail is written
        as an .eml file, which is how the lab tests it. For an SMTP server
        with authentication the nightly run uses the credential in
        Mail.CredentialName (see Save-PSBarCredential).

    .LINK
        about_PSBar
    #>
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    [OutputType('PSBar.MailResult')]
    param (
        [Parameter(Mandatory = $true, ValueFromPipeline = $true)]
        [AllowNull()]
        [AllowEmptyCollection()]
        [PSObject[]]$InputObject,

        [switch]$ToSupplier,

        [ValidateNotNull()]
        [pscredential]$Credential
    )

    begin {
        Assert-PSBarHostRole -HostRole Central -Reason 'Order proposals are sent from the central host.'
        Assert-PSBarPermission -Role Manager

        # ConfirmImpact High is meant for the mails to the suppliers. The mail
        # to the person responsible asks nothing, unless -Confirm is given.
        if (-not $ToSupplier -and -not $PSBoundParameters.ContainsKey('Confirm')) {
            $ConfirmPreference = 'None'
        }

        $lines = New-Object -TypeName 'System.Collections.Generic.List[object]'
        $config = Get-PSBarConfig -ErrorAction Stop
        $date   = [DateTime]::UtcNow.ToString('yyyy-MM-dd', [Globalization.CultureInfo]::InvariantCulture)
        $mailParameters = @{}
        if ($PSBoundParameters.ContainsKey('Credential')) { $mailParameters['Credential'] = $Credential }

        # One HTML table per supplier; every value is HTML-encoded.
        $toHtml = {
            param ($supplierLines)
            $encode = { param ($value) [System.Net.WebUtility]::HtmlEncode([string]$value) }
            $builder = New-Object -TypeName System.Text.StringBuilder
            foreach ($group in @($supplierLines | Group-Object -Property Supplier | Sort-Object -Property Name)) {
                $totalPacks = 0
                $null = $builder.AppendLine("<h2>$(& $encode $group.Name)</h2>")
                $null = $builder.AppendLine('<table border="1" cellpadding="4" cellspacing="0" style="border-collapse:collapse">')
                $null = $builder.AppendLine('<tr><th>Location</th><th>Product</th><th>Current stock</th><th>Average per day</th><th>Pack size</th><th>Packs</th><th>Quantity</th><th>Reason</th></tr>')
                foreach ($line in @($group.Group | Sort-Object -Property Location, Product)) {
                    $totalPacks += [int]$line.Packs
                    $null = $builder.AppendLine(('<tr><td>{0}</td><td>{1}</td><td>{2}</td><td>{3}</td><td>{4}</td><td>{5}</td><td>{6}</td><td>{7}</td></tr>' -f
                            (& $encode $line.Location), (& $encode $line.Product), (& $encode $line.CurrentStock), (& $encode $line.AvgPerDay),
                            (& $encode $line.PackSize), (& $encode $line.Packs), (& $encode $line.OrderQuantity), (& $encode $line.Reason)))
                }
                $null = $builder.AppendLine("<tr><td colspan=`"5`"><b>Total packs</b></td><td><b>$totalPacks</b></td><td colspan=`"2`"></td></tr>")
                $null = $builder.AppendLine('</table>')
            }
            $builder.ToString()
        }

        # Exports the lines to a new temporary folder; Excel, or CSV when
        # ImportExcel is missing. Returns the folder and the files.
        $exportLines = {
            param ($exportedLines)
            $folder = Join-Path -Path ([IO.Path]::GetTempPath()) -ChildPath ('PSBar-' + [guid]::NewGuid().ToString())
            try {
                $files = @($exportedLines | Export-PSBarOrderProposal -Path $folder -Format Excel -Confirm:$false -WhatIf:$false -ErrorAction Stop)
            }
            catch {
                if ($_.Exception.Message -notlike '*ImportExcel*') { throw }
                Write-Warning "The attachment is CSV instead of Excel: $($_.Exception.Message)"
                $files = @($exportedLines | Export-PSBarOrderProposal -Path $folder -Format Csv -Confirm:$false -WhatIf:$false -ErrorAction Stop)
            }
            @{ Folder = $folder; Files = @($files | ForEach-Object { $_.FullName }) }
        }
    }

    process {
        foreach ($line in @($InputObject | Where-Object { $null -ne $_ })) { $lines.Add($line) }
    }

    end {
        if ($lines.Count -eq 0) {
            Write-Warning 'There are no order lines, so no mail was sent.'
            return
        }

        if (-not $ToSupplier) {
            # --- One mail to the person responsible ---
            $to = [string]$config.Mail['To']
            if ([string]::IsNullOrWhiteSpace($to)) {
                throw "Mail.To is not set in the configuration: add the mail address of the person responsible for orders (Set-PSBarConfig or the configuration file), or use -ToSupplier."
            }
            $suppliers = @($lines | ForEach-Object { $_.Supplier } | Sort-Object -Unique)
            if (-not $PSCmdlet.ShouldProcess($to, "Send the order proposal ($($lines.Count) line(s), $($suppliers.Count) supplier(s))")) { return }

            $export = $null
            try {
                $export = & $exportLines $lines
                $body = "<p>Order proposal of ${date}: $($lines.Count) line(s) for $($suppliers.Count) supplier(s). Check it before ordering.</p>" +
                        (& $toHtml $lines)
                Send-PSBarMail -To $to -Subject "PSBar order proposal $date" -HtmlBody $body -Attachment $export.Files @mailParameters -ErrorAction Stop
            }
            finally {
                if ($null -ne $export) { Remove-Item -LiteralPath $export.Folder -Recurse -Force -ErrorAction SilentlyContinue }
            }
            return
        }

        # --- One mail per supplier, with only its own lines ---
        $toOrder = @($lines | Where-Object { [int]$_.OrderQuantity -gt 0 })
        if ($toOrder.Count -eq 0) {
            Write-Warning 'There are no order lines with a quantity above 0, so no mail was sent.'
            return
        }
        foreach ($group in @($toOrder | Group-Object -Property Supplier | Sort-Object -Property Name)) {
            $address = [string]($group.Group | Where-Object { -not [string]::IsNullOrWhiteSpace([string]$_.SupplierEmail) } |
                                Select-Object -First 1 | ForEach-Object { $_.SupplierEmail })
            if ([string]::IsNullOrWhiteSpace($address)) {
                Write-Error -Message "Supplier '$($group.Name)' has no mail address, so its order was not sent. Add it with the supplier data." -TargetObject $group.Name
                continue
            }
            if (-not $PSCmdlet.ShouldProcess("$($group.Name) <$address>", "Send an order of $($group.Count) line(s)")) { continue }

            $export = $null
            try {
                $export = & $exportLines $group.Group
                $body = "<p>Order of $date.</p>" + (& $toHtml $group.Group)
                Send-PSBarMail -To $address -Subject "Order $($group.Name) $date" -HtmlBody $body -Attachment $export.Files @mailParameters -ErrorAction Stop
            }
            catch {
                Write-Error -Message "The order for $($group.Name) was not sent: $($_.Exception.Message)" -TargetObject $group.Name
            }
            finally {
                if ($null -ne $export) { Remove-Item -LiteralPath $export.Folder -Recurse -Force -ErrorAction SilentlyContinue }
            }
        }
    }
}
