function Complete-PSBarCategory {
    <#
    .SYNOPSIS
        Returns tab-completion results for a product category.

    .DESCRIPTION
        Used by the ArgumentCompleter of every -Category parameter. Returns
        the categories from the configuration that start with what the user
        typed. Without a configuration it returns nothing, so tab completion
        never shows an error.

    .PARAMETER WordToComplete
        What the user typed so far.

    .EXAMPLE
        Complete-PSBarCategory -WordToComplete 'Fr'

        Returns a completion result for 'Frisdrank'.
    #>
    [CmdletBinding()]
    [OutputType([System.Management.Automation.CompletionResult])]
    param (
        [AllowEmptyString()]
        [string]$WordToComplete = ''
    )

    try {
        $categories = @((Get-PSBarConfig -ErrorAction Stop -WarningAction SilentlyContinue).Categories)
    }
    catch {
        return
    }

    $typed = $WordToComplete.Trim("'", '"')
    foreach ($category in ($categories | Where-Object { $_ -like "$typed*" } | Sort-Object)) {
        # A name with a space must be quoted to be one argument.
        $text = $category
        if ($category -match '\s') {
            $text = "'$category'"
        }
        New-Object -TypeName System.Management.Automation.CompletionResult -ArgumentList $text, $category, 'ParameterValue', $category
    }
}
