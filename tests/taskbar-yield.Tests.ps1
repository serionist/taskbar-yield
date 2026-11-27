# Pester 5 tests. The rule is tested as a pure function; the engine is started and stopped once, as a process.

BeforeAll {
  $script:Tool = Join-Path (Split-Path -Parent $PSScriptRoot) 'taskbar-yield.ps1'
  & $script:Tool load

  function New-Rect {
    param([int]$Left, [int]$Top, [int]$Right, [int]$Bottom)
    New-Object TaskbarYield.Rect $Left, $Top, $Right, $Bottom
  }

  function Test-Yield {
    param($Window, $Taskbar, $Monitor, [bool]$HasCaption = $false, [bool]$IncludeCaptioned = $false)
    [TaskbarYield.Rules]::ShouldYield($Window, $Taskbar, $Monitor, $HasCaption, $IncludeCaptioned)
  }

  # A 7680x2160 monitor with a 60 pixel taskbar along the bottom.
  $script:Monitor = New-Rect 0 0 7680 2160
  $script:Taskbar = New-Rect 0 2100 7680 2160
}

Describe 'Rules.ShouldYield' {
  It 'yields to a borderless window that fills the middle of the monitor at full height' {
    Test-Yield (New-Rect 1920 0 5760 2160) $Taskbar $Monitor | Should -BeTrue
  }

  It 'leaves a window that ends at the top of the taskbar' {
    Test-Yield (New-Rect 1920 0 5760 2100) $Taskbar $Monitor | Should -BeFalse
  }

  It 'leaves a window that covers the whole monitor, which Windows handles' {
    Test-Yield (New-Rect 0 0 7680 2160) $Taskbar $Monitor | Should -BeFalse
  }

  It 'leaves a window larger than the monitor' {
    Test-Yield (New-Rect -8 -8 7688 2168) $Taskbar $Monitor | Should -BeFalse
  }

  It 'leaves a window with a title bar by default' {
    Test-Yield (New-Rect 1920 0 5760 2160) $Taskbar $Monitor -HasCaption $true | Should -BeFalse
  }

  It 'yields to a window with a title bar when captioned windows are included' {
    Test-Yield (New-Rect 1920 0 5760 2160) $Taskbar $Monitor -HasCaption $true -IncludeCaptioned $true |
      Should -BeTrue
  }

  It 'leaves a window that covers only part of the taskbar''s thickness' {
    Test-Yield (New-Rect 1920 0 5760 2130) $Taskbar $Monitor | Should -BeFalse
  }

  It 'leaves a window that covers less than 100 pixels of the taskbar''s length' {
    Test-Yield (New-Rect 1920 0 2010 2160) $Taskbar $Monitor | Should -BeFalse
  }

  It 'yields to a window that runs past the bottom of the monitor' {
    Test-Yield (New-Rect 1920 200 5760 2400) $Taskbar $Monitor | Should -BeTrue
  }

  It 'leaves a window on another monitor' {
    Test-Yield (New-Rect 7680 0 9600 1080) $Taskbar $Monitor | Should -BeFalse
  }

  It 'ignores an auto-hidden taskbar, of which two pixels are on screen' {
    Test-Yield (New-Rect 1920 0 5760 2160) (New-Rect 0 2158 7680 2218) $Monitor | Should -BeFalse
  }

  It 'yields over a taskbar along the top' {
    Test-Yield (New-Rect 1920 0 5760 2160) (New-Rect 0 0 7680 60) $Monitor | Should -BeTrue
  }

  It 'yields over a taskbar along the left side' {
    Test-Yield (New-Rect 0 0 3840 2000) (New-Rect 0 0 60 2160) $Monitor | Should -BeTrue
  }

  It 'leaves a window beside a taskbar along the left side' {
    Test-Yield (New-Rect 60 0 3840 2160) (New-Rect 0 0 60 2160) $Monitor | Should -BeFalse
  }
}

Describe 'Rect' {
  It 'gives an empty intersection a width or height of zero or less' {
    $none = [TaskbarYield.Rect]::Intersect((New-Rect 0 0 10 10), (New-Rect 20 20 30 30))
    ($none.Width -le 0 -or $none.Height -le 0) | Should -BeTrue
  }
}

Describe 'The engine' {
  It 'starts, refuses a second instance, and stops when asked' {
    if ([TaskbarYield.Engine]::IsRunning()) {
      Set-ItResult -Skipped -Because 'an instance is already running in this session'
      return
    }
    $log = Join-Path $TestDrive 'run.log'
    $host5 = Join-Path $PSHOME 'powershell.exe'
    if (-not (Test-Path $host5)) { $host5 = (Get-Process -Id $PID).Path }
    $arguments = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$Tool`"", 'run', '-LogPath', "`"$log`"")
    $first = Start-Process -FilePath $host5 -ArgumentList $arguments -WindowStyle Hidden -PassThru
    try {
      foreach ($attempt in 1..50) {
        if ([TaskbarYield.Engine]::IsRunning()) { break }
        Start-Sleep -Milliseconds 200
      }
      [TaskbarYield.Engine]::IsRunning() | Should -BeTrue

      $second = Start-Process -FilePath $host5 -ArgumentList $arguments -WindowStyle Hidden -PassThru -Wait
      $second.ExitCode | Should -Be 1

      [TaskbarYield.Engine]::SignalStop() | Should -BeTrue
      $first.WaitForExit(10000) | Should -BeTrue
      [TaskbarYield.Engine]::IsRunning() | Should -BeFalse
      $lines = Get-Content -LiteralPath $log
      $lines[0] | Should -Match 'started$'
      $lines[-1] | Should -Match 'stopped$'
    }
    finally {
      if (-not $first.HasExited) { $first.Kill() }
    }
  }
}
