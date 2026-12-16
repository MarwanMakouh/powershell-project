function New-PSBarProductPanel {
    <#
    .SYNOPSIS
        Makes the side panel Nieuw product of the tab Voorraad, hidden until the button + Nieuw product is clicked.

    .DESCRIPTION
        A white panel of 380 pixels wide, docked on the right of the tab
        over its full height, with a thin grey line on its left. The table
        stays visible next to it. From top to bottom:

          - the title Nieuw product and a line that says where the product
            goes: the central catalog, and the bar locations at the next
            synchronization
          - Naam, Categorie (from Categories in the configuration),
            Leverancier ((geen) or a supplier of Get-PSBarSupplier),
            Stuks per verpakking and Minimumvoorraad
          - below every field a grey hint with the limits, or a red reason
            when the field is wrong (Update-PSBarProductPanel, with the
            pure function ConvertFrom-PSBarProductForm)
          - a preview of how the product will show in the order proposal
          - Annuleren and Toevoegen; Toevoegen stays grey as long as a field
            is wrong

        Show-PSBarProductPanel opens it, Hide-PSBarProductPanel closes it,
        Add-PSBarUiProduct adds the product with New-PSBarProduct.

    .PARAMETER State
        The hashtable of the tab Voorraad (see New-PSBarStockTab).

    .EXAMPLE
        $State.ProductPanel = New-PSBarProductPanel -State $State
    #>
    [Diagnostics.CodeAnalysis.SuppressMessageAttribute('PSUseShouldProcessForStateChangingFunctions', '',
        Justification = 'Only creates controls in memory; nothing outside the process changes.')]
    [CmdletBinding()]
    [OutputType([System.Object])]
    param (
        [Parameter(Mandatory = $true)]
        [ValidateNotNull()]
        [hashtable]$State
    )

    $fontName  = (Get-PSBarUiTheme).FontName
    $labelFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9, ([System.Drawing.FontStyle]::Bold)
    $fieldFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 11
    $smallFont = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 8
    $muted = Get-PSBarUiColor -Name MutedText
    $text  = Get-PSBarUiColor -Name Text

    $panel = New-Object -TypeName System.Windows.Forms.Panel
    $panel.Name      = 'ProductPanel'
    $panel.Dock      = [System.Windows.Forms.DockStyle]::Right
    $panel.Width     = 380
    $panel.Visible   = $false
    $panel.BackColor = Get-PSBarUiColor -Name Surface
    $panel.Padding   = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 1, 0, 0, 0
    $panel.Tag = @{
        State      = $State
        Categories = @()
        Line       = Get-PSBarUiColor -Name GridLine
        Hint       = @{ Name = '2 tot 60 tekens'; Category = ''; Supplier = 'Optioneel'; PackSize = '1 tot 100'; MinStock = '0 tot 1000' }
    }
    $panel.Add_Paint({
            param ($source, $paintArgs)
            $pen = New-Object -TypeName System.Drawing.Pen -ArgumentList $source.Tag.Line
            try { $paintArgs.Graphics.DrawLine($pen, 0, 0, 0, $source.Height) }
            finally { $pen.Dispose() }
        })

    $title = New-Object -TypeName System.Windows.Forms.Label
    $title.Text      = 'Nieuw product'
    $title.AutoSize  = $true
    $title.Font      = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 15, ([System.Drawing.FontStyle]::Bold)
    $title.ForeColor = $text
    $title.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList 20, 16
    $intro = New-Object -TypeName System.Windows.Forms.Label
    $intro.Text        = 'Komt in de centrale catalogus, en bij de volgende synchronisatie op elk verbruikspunt.'
    $intro.AutoSize    = $true
    $intro.MaximumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 340, 0
    $intro.Font        = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9
    $intro.ForeColor   = $muted
    $intro.Location    = New-Object -TypeName System.Drawing.Point -ArgumentList 20, 50
    $panel.Controls.AddRange([System.Windows.Forms.Control[]]@($title, $intro))

    # A field: a bold label, the input, and a line for the hint or the reason.
    $fields = @(
        @{ Key = 'Name';     Label = 'Naam';                 Kind = 'Text';  X = 20;  Y = 96;  Width = 340 }
        @{ Key = 'Category'; Label = 'Categorie';            Kind = 'Combo'; X = 20;  Y = 170; Width = 165 }
        @{ Key = 'Supplier'; Label = 'Leverancier';          Kind = 'Combo'; X = 195; Y = 170; Width = 165 }
        @{ Key = 'PackSize'; Label = 'Stuks per verpakking'; Kind = 'Text';  X = 20;  Y = 244; Width = 165 }
        @{ Key = 'MinStock'; Label = 'Minimumvoorraad';      Kind = 'Text';  X = 195; Y = 244; Width = 165 }
    )
    foreach ($field in $fields) {
        $caption = New-Object -TypeName System.Windows.Forms.Label
        $caption.Text      = $field.Label
        $caption.AutoSize  = $true
        $caption.Font      = $labelFont
        $caption.ForeColor = Get-PSBarUiColor -Name TableHeaderText
        $caption.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList $field.X, $field.Y

        if ($field.Kind -eq 'Combo') {
            $box = New-Object -TypeName System.Windows.Forms.ComboBox
            $box.DropDownStyle = [System.Windows.Forms.ComboBoxStyle]::DropDownList
            $box.FlatStyle     = [System.Windows.Forms.FlatStyle]::Flat
            $box.Add_SelectedIndexChanged({ param ($source) Update-PSBarProductPanel -Panel $source.Parent })
        }
        else {
            $box = New-Object -TypeName System.Windows.Forms.TextBox
            $box.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
            $box.Add_TextChanged({ param ($source) Update-PSBarProductPanel -Panel $source.Parent })
        }
        $box.Name     = "Product$($field.Key)"
        $box.Font     = $fieldFont
        $box.Width    = $field.Width
        $box.Location = New-Object -TypeName System.Drawing.Point -ArgumentList $field.X, ($field.Y + 20)

        $message = New-Object -TypeName System.Windows.Forms.Label
        $message.Name      = "Product$($field.Key)Message"
        $message.AutoSize  = $true
        $message.Font      = $smallFont
        $message.ForeColor = $muted
        $message.Text      = [string]$panel.Tag.Hint[$field.Key]
        $message.Location  = New-Object -TypeName System.Drawing.Point -ArgumentList $field.X, ($field.Y + 50)

        $panel.Controls.AddRange([System.Windows.Forms.Control[]]@($caption, $box, $message))
    }

    $preview = New-Object -TypeName System.Windows.Forms.Label
    $preview.Name        = 'ProductPreview'
    $preview.AutoSize    = $false
    $preview.Size        = New-Object -TypeName System.Drawing.Size -ArgumentList 340, 64
    $preview.Location    = New-Object -TypeName System.Drawing.Point -ArgumentList 20, 322
    $preview.Padding     = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 10, 8, 10, 8
    $preview.BorderStyle = [System.Windows.Forms.BorderStyle]::FixedSingle
    $preview.BackColor   = Get-PSBarUiColor -Name Background
    $preview.ForeColor   = $muted
    $preview.Font        = New-Object -TypeName System.Drawing.Font -ArgumentList $fontName, 9
    $panel.Controls.Add($preview)

    # --- Annuleren and Toevoegen at the bottom ------------------------------------------------------
    $buttons = New-Object -TypeName System.Windows.Forms.FlowLayoutPanel
    $buttons.Name          = 'ProductButtons'
    $buttons.Dock          = [System.Windows.Forms.DockStyle]::Bottom
    $buttons.Height        = 64
    $buttons.FlowDirection = [System.Windows.Forms.FlowDirection]::RightToLeft
    $buttons.Padding       = New-Object -TypeName System.Windows.Forms.Padding -ArgumentList 0, 12, 14, 12
    $add = New-Object -TypeName System.Windows.Forms.Button
    $add.Name        = 'ProductAdd'
    $add.Text        = 'Toevoegen'
    $add.AutoSize    = $true
    $add.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 120, 38
    $add.Font        = $fieldFont
    $add.Enabled     = $false
    $add.Tag         = $State
    $add.Add_Click({ param ($source) Add-PSBarUiProduct -State $source.Tag })
    Set-PSBarUiButtonStyle -Button $add -Kind Primary
    $cancel = New-Object -TypeName System.Windows.Forms.Button
    $cancel.Name        = 'ProductCancel'
    $cancel.Text        = 'Annuleren'
    $cancel.AutoSize    = $true
    $cancel.MinimumSize = New-Object -TypeName System.Drawing.Size -ArgumentList 110, 38
    $cancel.Font        = $fieldFont
    $cancel.Tag         = $State
    $cancel.Add_Click({ param ($source) Hide-PSBarProductPanel -State $source.Tag })
    Set-PSBarUiButtonStyle -Button $cancel
    $buttons.Controls.AddRange([System.Windows.Forms.Control[]]@($add, $cancel))
    $panel.Controls.Add($buttons)

    $panel
}
