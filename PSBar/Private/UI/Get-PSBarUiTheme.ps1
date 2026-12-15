function Get-PSBarUiTheme {
    <#
    .SYNOPSIS
        Returns the colours and the font of the dashboard: one place for the whole look.

    .DESCRIPTION
        Every colour of the dashboard comes from here, so the tabs, the
        dialogs and the tables look alike, and a colour changes in one
        place. A pure function: it returns text, it builds no controls, so
        it can be tested anywhere.

        Returns a hashtable with:

          FontName   the font of every control: Segoe UI
          Colors     an ordered hashtable, name -> '#RRGGBB'

        The colours, a calm light look with one accent colour (blue):

          Header, HeaderText,      the dark band at the top of the window
          HeaderSubtext
          Background               the window behind everything
          Surface                  tables, tab pages, buttons that are not
                                   the main action
          Border, GridLine         lines around and inside the tables
          TableHeader,             the header row of a table
          TableHeaderText
          Text, MutedText          normal text, and hints
          Accent, AccentHover,     the main action of a tab (Opslaan,
          AccentPressed,           Mailen, Synchroniseren), and the active
          AccentText               tab in the navigation
          Selection                a selected row or the active tab
          SecondaryHover,          a normal button under the mouse, pressed
          SecondaryPressed
          Disabled, DisabledText   a button that cannot be clicked now
          Success, Warning,        the colour of a row: Healthy, Warning,
          Danger, Neutral          Unreachable or below the minimum, and
                                   not counted or not checked
          WarningText              a warning text
          Input, InputActive       the column to type in on Tellen

        Success, Warning and Danger stay green, orange and red, as in
        version 1.4.0, but softer, so the text on them stays easy to read.

    .EXAMPLE
        (Get-PSBarUiTheme).Colors.Accent

        Returns '#2563EB'.

    .EXAMPLE
        $theme = Get-PSBarUiTheme
        $theme.Colors.Keys

        Lists the names of all colours.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    $colors = [ordered]@{
        Header           = '#1F2937'
        HeaderText       = '#FFFFFF'
        HeaderSubtext    = '#CBD5E1'
        Background       = '#F3F4F6'
        Surface          = '#FFFFFF'
        Border           = '#D1D5DB'
        GridLine         = '#E5E7EB'
        TableHeader      = '#F9FAFB'
        TableHeaderText  = '#374151'
        Text             = '#111827'
        MutedText        = '#6B7280'
        Accent           = '#2563EB'
        AccentHover      = '#1D4ED8'
        AccentPressed    = '#1E40AF'
        AccentText       = '#FFFFFF'
        Selection        = '#DBEAFE'
        SecondaryHover   = '#E5E7EB'
        SecondaryPressed = '#D1D5DB'
        Disabled         = '#E5E7EB'
        DisabledText     = '#9CA3AF'
        Success          = '#BBF7D0'
        Warning          = '#FDE68A'
        Danger           = '#FECACA'
        Neutral          = '#E5E7EB'
        WarningText      = '#B45309'
        Input            = '#FEF9C3'
        InputActive      = '#FDE047'
    }

    @{
        FontName = 'Segoe UI'
        Colors   = $colors
    }
}
