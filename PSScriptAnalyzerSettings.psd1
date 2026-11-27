@{
  Severity     = @('Error', 'Warning')
  ExcludeRules = @(
    # The script is a command-line tool, not a module: its helper functions take no -WhatIf.
    'PSUseShouldProcessForStateChangingFunctions'
  )
}
