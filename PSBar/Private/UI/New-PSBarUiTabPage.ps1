function New-PSBarUiTabPage {
    <#
    .SYNOPSIS
        Makes an empty tab page for the dashboard, with a placeholder text.

    .DESCRIPTION
        Shared by the functions that build the tabs (New-PSBarCountTab and
        the others), so every tab page has the same name, title, margins and
        white background (Surface of Get-PSBarUiTheme).
        With -Placeholder the page shows that text in the middle: the content
        of the tab comes in a next step.

    .PARAMETER Name
        The name of the page, for example 'Count'. Used to find it again.

    .PARAMETER Title
        The text on the tab, for example 'Tellen'.

    .PARAMETER Placeholder
        A text shown in the middle of the empty page. Optional.

    .EXAMPLE
        New-PSBarUiTabPage -Name Count -Title Tellen -Placeholder 'Hier komt de telling.'
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates a control in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Name,

        [Parameter(Mandatory = $true)]
        [ValidateNotNullOrEmpty()]
        [string]$Title,

        [string]$Placeholder
    )

    $page = New-Object -TypeName System.Windows.Forms.TabPage
    $page.Name    = $Name
    $page.Text    = $Title
    $page.Padding = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 16, 12, 16, 12
    $page.UseVisualStyleBackColor = $false
    $page.BackColor = Get-PSBarUiColor -Name Surface
    $page.ForeColor = Get-PSBarUiColor -Name Text
    if (-not [string]::IsNullOrWhiteSpace($Placeholder)) {
        $label = New-Object -TypeName System.Windows.Forms.Label
        $label.Name      = "${Name}Placeholder"
        $label.Text      = $Placeholder
        $label.Dock      = [System.Windows.Forms.DockStyle]::Fill
        $label.TextAlign = [System.Drawing.ContentAlignment]::MiddleCenter
        $label.ForeColor = Get-PSBarUiColor -Name MutedText
        $page.Controls.Add($label)
    }
    $page
}
