function Send-PSBarMail {
    <#
    .SYNOPSIS
        Sends one HTML mail, or writes it as an .eml file, with the Mail settings.

    .DESCRIPTION
        The only place in PSBar that sends mail. It reads Mail from the
        configuration and uses System.Net.Mail.SmtpClient, which is part of
        .NET on Windows PowerShell 5.1 and on PowerShell 7, so no extra module
        is needed.

        Mail.DeliveryMethod decides what happens:
          Smtp             the mail is sent through Mail.SmtpServer on
                           Mail.Port, encrypted with TLS when Mail.UseSsl is
                           $true. The account that logs on to the server is
                           -Credential, or else the credential named in
                           Mail.CredentialName (Get-PSBarCredential); without
                           both the mail is sent anonymously.
          PickupDirectory  nothing is sent: the mail is written as an .eml file
                           in Mail.PickupDirectory (made when it does not
                           exist; %NAME% environment variables are expanded).
                           For tests and demos without a mail server: an .eml
                           file opens in any mail program, with its
                           attachments.

        Why not Send-MailMessage: Microsoft marks that cmdlet as obsolete. It
        cannot guarantee a secure connection to the server, and PowerShell 7
        warns every time it is used. SmtpClient itself is also not
        recommended for new development by Microsoft (it does not support
        every modern protocol); the advised successor is MailKit, a module
        that would have to be shipped. Because every mail of PSBar goes
        through this one function, switching to MailKit later only changes
        this function: its parameters and its result stay the same for the
        callers.

        The sender is Mail.From. Subject and body are sent in UTF-8, so
        accents arrive correctly.

        Returns one PSBar.MailResult object with To, Subject, DeliveryMethod,
        Attachments (the file names), Path (the .eml file for
        PickupDirectory, otherwise empty) and SentUtc. Every mail is logged
        with Write-PSBarLog; a failure is logged as an Error and thrown again.

    .PARAMETER To
        One or more recipient addresses.

    .PARAMETER Subject
        The subject.

    .PARAMETER HtmlBody
        The body, as HTML.

    .PARAMETER Attachment
        Paths of files to attach. Every file must exist.

    .PARAMETER Credential
        Account for the SMTP server, asked with Get-Credential. Goes before
        Mail.CredentialName. Not used with PickupDirectory. Passwords are
        never stored in the configuration.

    .EXAMPLE
        Send-PSBarMail -To 'manager@bar.lab' -Subject 'Test' -HtmlBody '<p>Hello</p>' -Attachment C:\Temp\proposal.xlsx

        Sends the mail, or writes it as an .eml file, depending on
        Mail.DeliveryMethod in the configuration.
    #>
    [CmdletBinding()]
    [OutputType('PSBar.MailResult')]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string[]]$To,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Subject,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$HtmlBody,

        [ValidateScript({
                foreach ($file in $_) {
                    if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { throw "The attachment '$file' does not exist." }
                }
                $true
            })]
        [string[]]$Attachment = @(),

        [ValidateNotNull()]
        [pscredential]$Credential
    )

    $config = Get-PSBarConfig -ErrorAction Stop
    $mail   = $config.Mail
    $method = 'Smtp'
    if (-not [string]::IsNullOrEmpty([string]$mail['DeliveryMethod'])) { $method = [string]$mail['DeliveryMethod'] }
    $recipients = ($To -join ', ')

    $message = $null
    $client  = $null
    try {
        $message = New-Object -TypeName System.Net.Mail.MailMessage
        $message.From            = New-Object -TypeName System.Net.Mail.MailAddress -ArgumentList ([string]$mail['From'])
        foreach ($address in $To) { $message.To.Add($address) }
        $message.Subject         = $Subject
        $message.SubjectEncoding = [System.Text.Encoding]::UTF8
        $message.Body            = $HtmlBody
        $message.BodyEncoding    = [System.Text.Encoding]::UTF8
        $message.IsBodyHtml      = $true
        foreach ($file in $Attachment) {
            $fullPath = (Resolve-Path -LiteralPath $file -ErrorAction Stop).ProviderPath
            $message.Attachments.Add((New-Object -TypeName System.Net.Mail.Attachment -ArgumentList $fullPath))
        }

        $client = New-Object -TypeName System.Net.Mail.SmtpClient
        $emlPath = $null
        if ($method -eq 'PickupDirectory') {
            # SmtpClient needs a full path for the pickup folder.
            $folder = [Environment]::ExpandEnvironmentVariables([string]$mail['PickupDirectory'])
            $folder = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($folder)
            if (-not (Test-Path -LiteralPath $folder -PathType Container)) {
                $null = New-Item -Path $folder -ItemType Directory -Force -ErrorAction Stop
            }
            $client.DeliveryMethod          = [System.Net.Mail.SmtpDeliveryMethod]::SpecifiedPickupDirectory
            $client.PickupDirectoryLocation = $folder
            # SmtpClient picks a random file name: compare the folder before and after.
            $before = @{}
            foreach ($item in @(Get-ChildItem -LiteralPath $folder -Filter '*.eml' -File)) { $before[$item.FullName] = $true }
            $client.Send($message)
            $newFile = Get-ChildItem -LiteralPath $folder -Filter '*.eml' -File |
                Where-Object { -not $before.ContainsKey($_.FullName) } |
                Sort-Object -Property LastWriteTimeUtc -Descending |
                Select-Object -First 1
            if ($null -ne $newFile) { $emlPath = $newFile.FullName }
        }
        else {
            $client.DeliveryMethod = [System.Net.Mail.SmtpDeliveryMethod]::Network
            $client.Host           = [string]$mail['SmtpServer']
            $client.Port           = [int]$mail['Port']
            $client.EnableSsl      = ($mail['UseSsl'] -eq $true)
            if ($PSBoundParameters.ContainsKey('Credential')) {
                $client.Credentials = $Credential.GetNetworkCredential()
            }
            elseif (-not [string]::IsNullOrWhiteSpace([string]$mail['CredentialName'])) {
                # Stored with Save-PSBarCredential; only readable by the account that stored it.
                $client.Credentials = (Get-PSBarCredential -Name ([string]$mail['CredentialName']) -ErrorAction Stop).GetNetworkCredential()
            }
            $client.Send($message)
        }
    }
    catch {
        $reason = $_.Exception.Message
        if ($null -ne $_.Exception.InnerException) { $reason += " $($_.Exception.InnerException.Message)" }
        Write-PSBarLog -Message "Mail '$Subject' to $recipients via $method failed: $reason" -Level Error
        throw "The mail '$Subject' to $recipients could not be sent ($method): $reason"
    }
    finally {
        # Releases the attachment files and the connection.
        if ($null -ne $message) { $message.Dispose() }
        if ($null -ne $client) { $client.Dispose() }
    }

    $where = 'through ' + [string]$mail['SmtpServer']
    if ($method -eq 'PickupDirectory') { $where = "as $emlPath" }
    Write-PSBarLog -Message "Mail '$Subject' to $recipients $where, $(@($Attachment).Count) attachment(s)." -Level Info

    [PSCustomObject]@{
        PSTypeName     = 'PSBar.MailResult'
        To             = $recipients
        Subject        = $Subject
        DeliveryMethod = $method
        Attachments    = @($Attachment | ForEach-Object { Split-Path -Path $_ -Leaf })
        Path           = $emlPath
        SentUtc        = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ', [Globalization.CultureInfo]::InvariantCulture)
    }
}
