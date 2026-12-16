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

        The colours, version 1.5.0: a light look with one accent colour,
        indigo, and neutral greys:

          Background               the window behind everything, and every
                                   second row of a table
          Surface                  the side bar, the top bar, tables, cards
                                   and buttons that are not the main action
          Border, GridLine         lines around and inside the tables
          TableHeader,             the header row of a table
          TableHeaderText
          Text, MutedText          normal text, and hints
          Accent, AccentHover,     the main action of a tab (Opslaan,
          AccentPressed,           Mailen, Synchroniseren) and the logo
          AccentText
          Selection                a selected row
          NavActive,               the button of the visible tab in the
          NavActiveText            side bar
          Initial, InitialText     the square with the first letter of a
                                   tab in the side bar
          Avatar, AvatarText       the circle with the initials of the user
          SecondaryHover,          a normal button under the mouse, pressed
          SecondaryPressed
          Disabled, DisabledText   a button that cannot be clicked now
          Success, Warning,        the colour of a row: below the minimum,
          Danger, Neutral          not counted, not checked
          DotBlue, DotGreen,       the small dot in front of a figure in the
          DotAmber, DotRed,        summary bar
          DotGrey
          WarningText, DangerText  a warning text, and an error text (the
                                   message of an unreachable host)
          SegmentActive,           the chosen button of a row of filter
          SegmentActiveText        buttons (Alle, Frisdrank, ...)
          SkeletonBase,            the grey bars that stand in for the data
          SkeletonShine            while it loads, and the light shine that
                                   moves over them
          Input, InputActive       the column to type in on Tellen

    .EXAMPLE
        (Get-PSBarUiTheme).Colors.Accent

        Returns '#4F46E5'.

    .EXAMPLE
        $theme = Get-PSBarUiTheme
        $theme.Colors.Keys

        Lists the names of all colours.
    #>
    [CmdletBinding()]
    [OutputType([hashtable])]
    param ()

    $colors = [ordered]@{
        Background       = '#F9FAFB'
        Surface          = '#FFFFFF'
        Border           = '#D1D5DB'
        GridLine         = '#E5E7EB'
        TableHeader      = '#FFFFFF'
        TableHeaderText  = '#4B5563'
        Text             = '#111827'
        MutedText        = '#6B7280'
        Accent           = '#4F46E5'
        AccentHover      = '#4338CA'
        AccentPressed    = '#3730A3'
        AccentText       = '#FFFFFF'
        Selection        = '#E0E7FF'
        NavActive        = '#E0E7FF'
        NavActiveText    = '#312E81'
        Initial          = '#F3F4F6'
        InitialText      = '#4B5563'
        Avatar           = '#111827'
        AvatarText       = '#C7D2FE'
        SecondaryHover   = '#F3F4F6'
        SecondaryPressed = '#E5E7EB'
        Disabled         = '#F3F4F6'
        DisabledText     = '#9CA3AF'
        Success          = '#BBF7D0'
        Warning          = '#FDE68A'
        Danger           = '#FECACA'
        Neutral          = '#E5E7EB'
        DotBlue          = '#2563EB'
        DotGreen         = '#16A34A'
        DotAmber         = '#D97706'
        DotRed           = '#DC2626'
        DotGrey          = '#9CA3AF'
        WarningText      = '#B45309'
        DangerText       = '#B91C1C'
        SegmentActive    = '#111827'
        SegmentActiveText = '#FFFFFF'
        SkeletonBase     = '#E5E7EB'
        SkeletonShine    = '#F9FAFB'
        Input            = '#FEF9C3'
        InputActive      = '#FDE047'
    }

    @{
        FontName = 'Segoe UI'
        Colors   = $colors
    }
}
