<# :batBegin
@echo off
chcp 65001 >nul
setlocal DisableDelayedExpansion
set CMDARGS=%*
set "CURDIR=%CD%"
set "BATFILE=%~f0"
powershell -NoProfile -Command "& ([scriptblock]::Create([System.IO.File]::ReadAllText($env:BATFILE, [System.Text.Encoding]::UTF8)))"
exit /b %ERRORLEVEL%
:batEnd #>

Add-Type -TypeDefinition 'public class Win32Crc32 {
	[System.Runtime.InteropServices.DllImport("ntdll.dll", CallingConvention = System.Runtime.InteropServices.CallingConvention.StdCall)]
	public static extern uint RtlComputeCrc32(uint dwInitial, byte[] pData, int iLen);
}'

Add-Type -TypeDefinition 'public class Win32LongName {
	[System.Runtime.InteropServices.DllImport("kernel32.dll", CharSet = System.Runtime.InteropServices.CharSet.Unicode, SetLastError = true)]
	public static extern uint GetLongPathNameW(string lpszShortPath, System.Text.StringBuilder lpszLongPath, uint cchBuffer);
}'

enum HashMode {
	No
	All
	Duplicates
	SearchPaths
}

enum PathMode {
	Relative
	RelativeNested
	DriveRelative
	Absolute
}

enum MaskMode {
	EntInclude
	EntExclude
	HashInclude
	HashExclude
}

enum TimeMode {
	EntTime
	HashTime
}

enum TimeUnit {
	Minutes
	Hours
	Days
	Months
	Years
}

class CustomException : System.Exception {
	CustomException([string]$message) : base($message) {}
}

$script:opt = [PSCustomObject]@{
	ShowMenu = $true
	DuplicateEntries = $true
	MissingFiles = $true
	MissingEntries = $true
	VerifyHashes = [HashMode]::No
	EntInclude = @()
	EntExclude = @()
	EntTimeUnit = $null
	EntTime = 0
	HashInclude = @()
	HashExclude = @()
	HashTimeUnit = $null
	HashTime = 0
	HashMatches = $true
	NewEntryPaths = [PathMode]::RelativeNested
	SystemResolution = $true
	Update = $false
	UpdateMsg = $true
	Log = $false
	LogMsg = $true
	Safe = $false
	NoAuto = $false
	Batch = $false
}

$script:stat = [PSCustomObject]@{
	GlobalErr = 0
	CheckErr = 0
	UpdateErr = 0
	FilesChecked = 0
	FilesCheckedErr = 0
	FilesNotChecked = 0
	FilesUpdated = 0
	FilesUpdatedErr = 0
	FilesNotUpdated = 0
	FilesEmpty = 0
	SearchEmpty = 0
	EntChecked = 0
	LinesSkipped = 0
	DuplicateEntries = 0
	MissingEntries = 0
	MissingFiles = 0
	HashesCalculated = 0
	HashesNotCalculated = 0
	HashMismatches = 0
	HashesUpdated = 0
	EntDeleted = 0
	EntAdded = 0
	EntNotAdded = 0
}

$script:algorithms = @{
	'.sfv' = 'CRC32'
	'.md5' = 'MD5'
	'.sha1' = 'SHA1'
	'.sha256' = 'SHA256'
	'.sha384' = 'SHA384'
	'.sha512' = 'SHA512'
}

$script:ansi = [System.Text.Encoding]::GetEncoding([System.Globalization.CultureInfo]::CurrentCulture.TextInfo.ANSICodePage, [System.Text.EncoderExceptionFallback]::new(), [System.Text.DecoderExceptionFallback]::new())
$script:utf = [System.Text.UTF8Encoding]::new($false, $true)
$script:regexOpt = [System.Text.RegularExpressions.RegexOptions]::Compiled
$script:regexDupSep = [regex]::new('\\{2,}', $script:regexOpt)
$script:regexDrivePath = [regex]::new('^[a-zA-Z]:', $script:regexOpt)

function Show-Menu {
	$restart = $true
	while ($restart) {
		Invoke-ClearHost
		Write-Host '╔═══════════════════════╗'
		Write-Host '║ Checksum List Checker ║'
		Write-Host '╚═══════════════════════╝'
		Write-Host ''
		if ($script:files.Count -eq 0) {
			Write-Host 'Checksum files: None' -ForegroundColor Red
		} elseif ($script:files.Count -eq 1) {
			Write-Host ('Checksum file: ' + (Remove-LongPrefix $script:files[0].FullName))
		} else {
			Write-Host ('Checksum files: ' + $script:files.Count)
		}
		if ($script:auto) {
			if ($script:opt.NoAuto) {
				Write-Host 'Search paths: None'
			} else {
				Write-Host 'Search paths: Auto'
			}
		} elseif ($script:paths.Count -eq 1) {
			Write-Host ('Search path: ' + (Remove-LongPrefix $script:paths[0]))
		} else {
			Write-Host ('Search paths: ' + $script:paths.Count)
		}
		Write-Host ''
		if ($script:files.Count -gt 0) {
			Write-Host '1.  [Start check]' -ForegroundColor Green
		} else {
			Write-Host '1.  [Start check]' -ForegroundColor DarkGreen
		}
		Write-Host ''
		if ($script:opt.DuplicateEntries) {
			Write-Host '2.  Check for ' -NoNewline
			Write-Host 'duplicate entries' -ForegroundColor Cyan -NoNewline
			Write-Host ': Yes'
		} else {
			Write-Host '2.  Check for ' -ForegroundColor DarkGray -NoNewline
			Write-Host 'duplicate entries' -ForegroundColor DarkCyan -NoNewline
			Write-Host ': No' -ForegroundColor DarkGray
		}
		if ($script:opt.MissingFiles) {
			Write-Host '3.  Check for ' -NoNewline
			Write-Host 'missing files' -ForegroundColor Magenta -NoNewline
			Write-Host ': Yes'
		} else {
			Write-Host '3.  Check for ' -ForegroundColor DarkGray -NoNewline
			Write-Host 'missing files' -ForegroundColor DarkMagenta -NoNewline
			Write-Host ': No' -ForegroundColor DarkGray
		}
		if ($script:auto -and $script:opt.NoAuto) {
			Write-Host '4.  Check for ' -ForegroundColor DarkGray -NoNewline
			Write-Host 'missing entries' -ForegroundColor DarkYellow -NoNewline
			Write-Host ': Not available' -ForegroundColor DarkGray
		} elseif ($script:opt.MissingEntries) {
			Write-Host '4.  Check for ' -NoNewline
			Write-Host 'missing entries' -ForegroundColor Yellow -NoNewline
			Write-Host ': Yes'
		} else {
			Write-Host '4.  Check for ' -ForegroundColor DarkGray -NoNewline
			Write-Host 'missing entries' -ForegroundColor DarkYellow -NoNewline
			Write-Host ': No' -ForegroundColor DarkGray
		}
		if ($script:opt.VerifyHashes -eq [HashMode]::All) {
			Write-Host '5.  Verify ' -NoNewline
			Write-Host 'hashes' -ForegroundColor Red -NoNewline
			Write-Host ' (slow): All'
		} elseif ($script:opt.VerifyHashes -eq [HashMode]::Duplicates) {
			Write-Host '5.  Verify ' -NoNewline
			Write-Host 'hashes' -ForegroundColor Red -NoNewline
			Write-Host ' (slow): Duplicates'
		} elseif ($script:opt.VerifyHashes -eq [HashMode]::SearchPaths) {
			Write-Host '5.  Verify ' -NoNewline
			Write-Host 'hashes' -ForegroundColor Red -NoNewline
			Write-Host ' (slow): By search paths'
		} else {
			Write-Host '5.  Verify ' -ForegroundColor DarkGray -NoNewline
			Write-Host 'hashes' -ForegroundColor DarkRed -NoNewline
			Write-Host ' (slow): No' -ForegroundColor DarkGray
		}
		Write-Host ''
		Write-Host '6.  Filter options'
		Write-Host ''
		if ($script:opt.MissingEntries -or ($script:opt.VerifyHashes -ne [HashMode]::No)) {
			if ($script:opt.HashMatches) {
				Write-Host '7.  Hash verification results: ' -NoNewline
				Write-Host 'All' -ForegroundColor Green
			} else {
				Write-Host '7.  Hash verification results: ' -NoNewline
				Write-Host 'Mismatches' -ForegroundColor Red
			}
		} else {
			Write-Host '7.  Hash verification results: Not available' -ForegroundColor DarkGray
		}
		if ($script:opt.MissingEntries) {
			if ($script:opt.NewEntryPaths -eq [PathMode]::Relative) {
				Write-Host '8.  New entry paths: Relative'
			} elseif ($script:opt.NewEntryPaths -eq [PathMode]::RelativeNested) {
				Write-Host '8.  New entry paths: Relative nested'
			} elseif ($script:opt.NewEntryPaths -eq [PathMode]::DriveRelative) {
				Write-Host '8.  New entry paths: Drive-relative'
			} else {
				Write-Host '8.  New entry paths: Absolute'
			}
		} else {
			Write-Host '8.  New entry paths: Not available' -ForegroundColor DarkGray
		}
		if ($script:opt.SystemResolution) {
			Write-Host '9.  Path resolution: System'
		} else {
			Write-Host '9.  Path resolution: Internal'
		}
		Write-Host ''
		Write-Host '10. Review checksum files and search paths'
		Write-Host ''
		Write-Host '0.  Exit'
		Write-Host ''
		$read = Read-Host 'Select option (0-10)'
		switch ($read.Trim()) {
			'' {
				$restart = $script:files.Count -eq 0
				break
			}
			'1' {
				$restart = $script:files.Count -eq 0
				break
			}
			'2' {
				$script:opt.DuplicateEntries = -not $script:opt.DuplicateEntries
				if ((-not $script:opt.DuplicateEntries) -and ($script:opt.VerifyHashes -eq [HashMode]::Duplicates)) { $script:opt.VerifyHashes = [HashMode]::No }
				break
			}
			'3' {
				$script:opt.MissingFiles = -not $script:opt.MissingFiles
				break
			}
			'4' {
				if (-not ($script:auto -and $script:opt.NoAuto)) { $script:opt.MissingEntries = -not $script:opt.MissingEntries }
				break
			}
			'5' {
				$modes = @(
					[HashMode]::No
					[HashMode]::All
					if ($script:opt.DuplicateEntries) { [HashMode]::Duplicates }
					if (-not ($script:auto -and $script:opt.NoAuto)) { [HashMode]::SearchPaths }
				)
				$idx = ($modes.IndexOf($script:opt.VerifyHashes) + 1) % $modes.Count
				$script:opt.VerifyHashes = $modes[$idx]
				break
			}
			'6' {
				Show-Filters
				break
			}
			'7' {
				if ($script:opt.MissingEntries -or ($script:opt.VerifyHashes -ne [HashMode]::No)) { $script:opt.HashMatches = -not $script:opt.HashMatches }
				break
			}
			'8' {
				if ($script:opt.MissingEntries) {
					$modes = @(
						[PathMode]::Relative
						[PathMode]::RelativeNested
						[PathMode]::DriveRelative
						[PathMode]::Absolute
					)
					$idx = ($modes.IndexOf($script:opt.NewEntryPaths) + 1) % $modes.Count
					$script:opt.NewEntryPaths = $modes[$idx]
				}
				break
			}
			'9' {
				$script:opt.SystemResolution = -not $script:opt.SystemResolution
				break
			}
			'10' {
				Show-Paths
				break
			}
			'0' {
				exit 0
			}
		}
	}
}

function Show-Filters {
	$restart = $true
	while ($restart) {
		Invoke-ClearHost
		Write-Host '╔═══════════════════════╗'
		Write-Host '║ Checksum List Checker ║'
		Write-Host '╚═══════════════════════╝'
		Write-Host ''
		if ($script:opt.MissingEntries) {
			Write-Host 'Missing entries check filter' -ForegroundColor Yellow
			Write-Host ''
			if ($script:opt.EntInclude) {
				Write-Host ('1. Include file mask: ' + ($script:opt.EntInclude -join '|'))
			} else {
				Write-Host '1. Include file mask: None' -ForegroundColor DarkGray
			}
			if ($script:opt.EntExclude) {
				Write-Host ('2. Exclude file mask: ' + ($script:opt.EntExclude -join '|'))
			} else {
				Write-Host '2. Exclude file mask: None' -ForegroundColor DarkGray
			}
			if ($script:opt.EntTime -gt 0) {
				Write-Host ('3. File modification time (' + (Get-TimeUnit $script:opt.EntTimeUnit) + '): ' + $script:opt.EntTime)
			} else {
				Write-Host '3. File modification time: None' -ForegroundColor DarkGray
			}
		} else {
			Write-Host 'Missing entries check filter' -ForegroundColor DarkYellow
			Write-Host ''
			Write-Host '1. Include file mask: Not available' -ForegroundColor DarkGray
			Write-Host '2. Exclude file mask: Not available' -ForegroundColor DarkGray
			Write-Host '3. File modification time: Not available' -ForegroundColor DarkGray
		}
		Write-Host ''
		if ($script:opt.VerifyHashes -ne [HashMode]::No) {
			Write-Host 'Hash verification filter' -ForegroundColor Red
			Write-Host ''
			if ($script:opt.HashInclude) {
				Write-Host ('4. Include file mask: ' + ($script:opt.HashInclude -join '|'))
			} else {
				Write-Host '4. Include file mask: None' -ForegroundColor DarkGray
			}
			if ($script:opt.HashExclude) {
				Write-Host ('5. Exclude file mask: ' + ($script:opt.HashExclude -join '|'))
			} else {
				Write-Host '5. Exclude file mask: None' -ForegroundColor DarkGray
			}
			if ($script:opt.HashTime -gt 0) {
				Write-Host ('6. File modification time (' + (Get-TimeUnit $script:opt.HashTimeUnit) + '): ' + $script:opt.HashTime)
			} else {
				Write-Host '6. File modification time: None' -ForegroundColor DarkGray
			}
		} else {
			Write-Host 'Hash verification filter' -ForegroundColor DarkRed
			Write-Host ''
			Write-Host '4. Include file mask: Not available' -ForegroundColor DarkGray
			Write-Host '5. Exclude file mask: Not available' -ForegroundColor DarkGray
			Write-Host '6. File modification time: Not available' -ForegroundColor DarkGray
		}
		Write-Host ''
		Write-Host '0. [Back to menu]' -ForegroundColor Green
		Write-Host ''
		$read = Read-Host 'Select option (0-6)'
		switch ($read.Trim()) {
			'' {
				$restart = $false
				break
			}
			'1' {
				if ($script:opt.MissingEntries) { Show-NewMask ([MaskMode]::EntInclude) }
				break
			}
			'2' {
				if ($script:opt.MissingEntries) { Show-NewMask ([MaskMode]::EntExclude) }
				break
			}
			'3' {
				if ($script:opt.MissingEntries) { Show-NewTime ([TimeMode]::EntTime) }
				break
			}
			'4' {
				if ($script:opt.VerifyHashes -ne [HashMode]::No) { Show-NewMask ([MaskMode]::HashInclude) }
				break
			}
			'5' {
				if ($script:opt.VerifyHashes -ne [HashMode]::No) { Show-NewMask ([MaskMode]::HashExclude) }
				break
			}
			'6' {
				if ($script:opt.VerifyHashes -ne [HashMode]::No) { Show-NewTime ([TimeMode]::HashTime) }
				break
			}
			'0' {
				$restart = $false
				break
			}
		}
	}
}

function Show-NewMask {
	param(
		[MaskMode]$Mode
	)
	try {
		Write-Host ''
		$masks = @(Get-FileMask (Read-Host 'File mask') -ErrSkip)
	} catch {
		$masks = @()
	}
	switch ($Mode) {
		([MaskMode]::EntInclude) {
			$script:opt.EntInclude = $masks
			break
		}
		([MaskMode]::EntExclude) {
			$script:opt.EntExclude = $masks
			break
		}
		([MaskMode]::HashInclude) {
			$script:opt.HashInclude = $masks
			break
		}
		([MaskMode]::HashExclude) {
			$script:opt.HashExclude = $masks
			break
		}
	}
}

function Show-NewTime {
	param(
		[TimeMode]$Mode
	)
	$unit = $null
	$time = 0
	try {
		Invoke-ClearHost
		Write-Host '╔═══════════════════════╗'
		Write-Host '║ Checksum List Checker ║'
		Write-Host '╚═══════════════════════╝'
		Write-Host ''
		Write-Host '1. Minutes'
		Write-Host '2. Hours'
		Write-Host '3. Days'
		Write-Host '4. Months'
		Write-Host '5. Years'
		Write-Host ''
		$read = Read-Host 'Select time unit (1-5)'
		switch ($read.Trim()) {
			'1' {
				$unit = [TimeUnit]::Minutes
				break
			}
			'2' {
				$unit = [TimeUnit]::Hours
				break
			}
			'3' {
				$unit = [TimeUnit]::Days
				break
			}
			'4' {
				$unit = [TimeUnit]::Months
				break
			}
			'5' {
				$unit = [TimeUnit]::Years
				break
			}
			default { throw }
		}
		Write-Host ''
		$read = Read-Host ('Time since last file modification (' + (Get-TimeUnit $unit) + ')')
		$time = [int]$read
		if ($null -eq (Get-FileTime $unit $time)) { throw }
	} catch {
		$unit = $null
		$time = 0
	}
	switch ($Mode) {
		([TimeMode]::EntTime) {
			$script:opt.EntTimeUnit = $unit
			$script:opt.EntTime = $time
			break
		}
		([TimeMode]::HashTime) {
			$script:opt.HashTimeUnit = $unit
			$script:opt.HashTime = $time
			break
		}
	}
}

function Show-Paths {
	$restart = $true
	while ($restart) {
		$restart = $false
		Invoke-ClearHost
		Write-Host '╔═══════════════════════╗'
		Write-Host '║ Checksum List Checker ║'
		Write-Host '╚═══════════════════════╝'
		Write-Host ''
		if ($script:auto -and (-not $script:opt.NoAuto)) {
			if ($script:files.Count -eq 0) {
				Write-Host 'Checksum files: None' -ForegroundColor Red
				Write-Host ''
			} else {
				foreach ($file in $script:files) {
					Write-Host ('Checksum file: ' + (Remove-LongPrefix $file.FullName))
					$fileDir = Add-LongPrefix $file.DirectoryName
					$baseDir = [System.IO.Path]::Combine($fileDir, $file.BaseName)
					if ([System.IO.Directory]::Exists($baseDir)) {
						Write-Host ('Search path: ' + (Remove-LongPrefix $baseDir))
					} else {
						Write-Host ('Search path: ' + (Remove-LongPrefix $fileDir))
					}
					Write-Host ''
				}
			}
		} else {
			if ($script:files.Count -eq 0) {
				Write-Host 'Checksum files: None' -ForegroundColor Red
			} elseif ($script:files.Count -eq 1) {
				Write-Host ('Checksum file: ' + (Remove-LongPrefix $script:files[0].FullName))
			} else {
				Write-Host 'Checksum files:'
				foreach ($file in $script:files) { Write-Host (Remove-LongPrefix $file.FullName) }
			}
			Write-Host ''
			if ($script:auto -and $script:opt.NoAuto) {
				Write-Host 'Search paths: None'
			} else {
				if ($script:paths.Count -eq 1) {
					Write-Host ('Search path: ' + (Remove-LongPrefix $script:paths[0]))
				} else {
					Write-Host 'Search paths:'
					foreach ($path in $script:paths) { Write-Host (Remove-LongPrefix $path) }
				}
			}
			Write-Host ''
		}
		$ret = $true
		while ($ret) {
			Write-Host 'Set new files and paths? (Yes / ' -NoNewline
			Write-Host '[No]' -ForegroundColor Green -NoNewline
			$read = Read-Host ')'
			switch -Regex ($read.Trim()) {
				'^$' {
					$ret = $false
					break
				}
				'^(y|yes)$' {
					Write-Host ''
					Show-NewPaths
					$restart = $true
					$ret = $false
					break
				}
				'^(n|no)$' {
					$ret = $false
					break
				}
			}
		}
	}
}

function Show-NewPaths {
	$read = Read-Host 'Checksum files'
	if ($read) { Parse-Args $read -Files }
	Write-Host ''
	$read = Read-Host 'Search paths'
	if ($read) {
		Parse-Args $read -Paths -ErrPause
		$script:auto = $script:paths.Count -eq 0
	} elseif (-not $script:auto) {
		$ret = $true
		while ($ret) {
			Write-Host ''
			Write-Host 'Clear search paths? (Yes / ' -NoNewline
			Write-Host '[No]' -ForegroundColor Green -NoNewline
			$read = Read-Host ')'
			switch -Regex ($read.Trim()) {
				'^$' {
					$ret = $false
					break
				}
				'^(y|yes)$' {
					$script:paths = @()
					$script:auto = $true
					$ret = $false
					break
				}
				'^(n|no)$' {
					$ret = $false
					break
				}
			}
		}
	}
	if ($script:auto -and $script:opt.NoAuto) {
		$script:opt.MissingEntries = $false
		if ($script:opt.VerifyHashes -eq [HashMode]::SearchPaths) { $script:opt.VerifyHashes = [HashMode]::No }
	}
}

function Parse-Args {
	param(
		[string]$Arguments,
		[switch]$Files,
		[switch]$Paths,
		[switch]$ErrPause
	)
	$argList = @([regex]::Matches($Arguments, '(?:[^\s"]|"[^"]*")+') | ForEach-Object { $_.Value })
	if ($argList.Count -eq 0) { return }
	$argErr = $false
	$fileArgs = [ordered]@{}
	$pathArgs = [ordered]@{}
	$sep = $Paths
	foreach ($argRaw in $argList) {
		$arg = $argRaw.Replace('"', '')
		if (-not ($Files -or $sep)) {
			$argOpt = @()
			$argVal = $null
			if ($arg -eq '--') {
				$sep = $true
				continue
			} elseif ($arg -match '^(--[^=]+=)(.*)$') {
				$argOpt = @($Matches[1])
				$argVal = $Matches[2]
			} elseif ($arg -match '^--.+$') {
				$argOpt = @($arg)
			} elseif ($arg -match '^-(.+)$') {
				$argOpt = @($Matches[1].ToCharArray() | ForEach-Object { '-' + $_ })
			}
			if ($argOpt.Count -gt 0) {
				try {
					foreach ($opt in $argOpt) {
						switch -Regex ($opt) {
							'^(-c|--check)$' {
								$script:opt.Update = $false
								$script:opt.ShowMenu = $false
								$script:opt.UpdateMsg = $false
								$script:opt.LogMsg = $false
								break
							}
							'^(-u|--update)$' {
								$script:opt.Update = $true
								$script:opt.ShowMenu = $false
								$script:opt.UpdateMsg = $false
								$script:opt.LogMsg = $false
								break
							}
							'^(-d|--skip-duplicates)$' {
								$script:opt.DuplicateEntries = $false
								if ($script:opt.VerifyHashes -eq [HashMode]::Duplicates) { $script:opt.VerifyHashes = [HashMode]::No }
								break
							}
							'^(-f|--skip-missing-files)$' {
								$script:opt.MissingFiles = $false
								break
							}
							'^(-e|--skip-missing-entries)$' {
								$script:opt.MissingEntries = $false
								break
							}
							'^(-v|--verify-all-hashes)$' {
								$script:opt.VerifyHashes = [HashMode]::All
								break
							}
							'^(-p|--verify-search-path-hashes)$' {
								$script:opt.VerifyHashes = [HashMode]::SearchPaths
								break
							}
							'^(-t|--verify-duplicate-hashes)$' {
								$script:opt.VerifyHashes = [HashMode]::Duplicates
								$script:opt.DuplicateEntries = $true
								break
							}
							'^(-m|--mismatches-only)$' {
								$script:opt.HashMatches = $false
								break
							}
							'^(-r|--relative-paths)$' {
								$script:opt.NewEntryPaths = [PathMode]::Relative
								break
							}
							'^(-x|--drive-relative-paths)$' {
								$script:opt.NewEntryPaths = [PathMode]::DriveRelative
								break
							}
							'^(-a|--absolute-paths)$' {
								$script:opt.NewEntryPaths = [PathMode]::Absolute
								break
							}
							'^(-i|--internal-resolution)$' {
								$script:opt.SystemResolution = $false
								break
							}
							'^(-l|--save-log)$' {
								$script:opt.LogMsg = $false
								$script:opt.Log = $true
								break
							}
							'^(-s|--safe)$' {
								$script:opt.Safe = $true
								break
							}
							'^(-n|--no-auto)$' {
								$script:opt.NoAuto = $true
								break
							}
							'^(-b|--batch)$' {
								$script:opt.Batch = $true
								break
							}
							'^--missing-entries-include=$' {
								$script:opt.EntInclude = @(Get-FileMask $argVal)
								$script:opt.MissingEntries = $true
								break
							}
							'^--missing-entries-exclude=$' {
								$script:opt.EntExclude = @(Get-FileMask $argVal)
								$script:opt.MissingEntries = $true
								break
							}
							'^--missing-entries-minutes=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Minutes) $intVal)) { throw }
								$script:opt.EntTime = $intVal
								$script:opt.EntTimeUnit = [TimeUnit]::Minutes
								$script:opt.MissingEntries = $true
								break
							}
							'^--missing-entries-hours=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Hours) $intVal)) { throw }
								$script:opt.EntTime = $intVal
								$script:opt.EntTimeUnit = [TimeUnit]::Hours
								$script:opt.MissingEntries = $true
								break
							}
							'^--missing-entries-days=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Days) $intVal)) { throw }
								$script:opt.EntTime = $intVal
								$script:opt.EntTimeUnit = [TimeUnit]::Days
								$script:opt.MissingEntries = $true
								break
							}
							'^--missing-entries-months=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Months) $intVal)) { throw }
								$script:opt.EntTime = $intVal
								$script:opt.EntTimeUnit = [TimeUnit]::Months
								$script:opt.MissingEntries = $true
								break
							}
							'^--missing-entries-years=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Years) $intVal)) { throw }
								$script:opt.EntTime = $intVal
								$script:opt.EntTimeUnit = [TimeUnit]::Years
								$script:opt.MissingEntries = $true
								break
							}
							'^--hashes-include=$' {
								$script:opt.HashInclude = @(Get-FileMask $argVal)
								if ($script:opt.VerifyHashes -eq [HashMode]::No) { $script:opt.VerifyHashes = [HashMode]::All }
								break
							}
							'^--hashes-exclude=$' {
								$script:opt.HashExclude = @(Get-FileMask $argVal)
								if ($script:opt.VerifyHashes -eq [HashMode]::No) { $script:opt.VerifyHashes = [HashMode]::All }
								break
							}
							'^--hashes-minutes=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Minutes) $intVal)) { throw }
								$script:opt.HashTime = $intVal
								$script:opt.HashTimeUnit = [TimeUnit]::Minutes
								if ($script:opt.VerifyHashes -eq [HashMode]::No) { $script:opt.VerifyHashes = [HashMode]::All }
								break
							}
							'^--hashes-hours=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Hours) $intVal)) { throw }
								$script:opt.HashTime = $intVal
								$script:opt.HashTimeUnit = [TimeUnit]::Hours
								if ($script:opt.VerifyHashes -eq [HashMode]::No) { $script:opt.VerifyHashes = [HashMode]::All }
								break
							}
							'^--hashes-days=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Days) $intVal)) { throw }
								$script:opt.HashTime = $intVal
								$script:opt.HashTimeUnit = [TimeUnit]::Days
								if ($script:opt.VerifyHashes -eq [HashMode]::No) { $script:opt.VerifyHashes = [HashMode]::All }
								break
							}
							'^--hashes-months=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Months) $intVal)) { throw }
								$script:opt.HashTime = $intVal
								$script:opt.HashTimeUnit = [TimeUnit]::Months
								if ($script:opt.VerifyHashes -eq [HashMode]::No) { $script:opt.VerifyHashes = [HashMode]::All }
								break
							}
							'^--hashes-years=$' {
								$intVal = [int]$argVal
								if ($null -eq (Get-FileTime ([TimeUnit]::Years) $intVal)) { throw }
								$script:opt.HashTime = $intVal
								$script:opt.HashTimeUnit = [TimeUnit]::Years
								if ($script:opt.VerifyHashes -eq [HashMode]::No) { $script:opt.VerifyHashes = [HashMode]::All }
								break
							}
							default { throw }
						}
					}
				} catch {
					Write-Host ('Invalid option: ' + $argRaw) -ForegroundColor Red
					$argErr = $true
				}
				continue
			}
		}
		try {
			$argObjects = @()
			if ((Remove-LongPrefix $arg) -match '[*?]') {
				$argName = [System.IO.Path]::GetFileName($arg)
				$argDir = [System.IO.Path]::GetDirectoryName($arg)
				if (-not $argDir) { $argDir = $script:curDir }
				$argDir = Get-LongPath $argDir
				$argObjects = @(Get-ChildItem -LiteralPath $argDir -Filter $argName -Force -ErrorAction SilentlyContinue)
			} else {
				$argName = Get-LongPath $arg
				$argObjects = @(Get-Item -LiteralPath $argName -Force -ErrorAction SilentlyContinue)
			}
			if ($argObjects.Count -eq 0) { throw }
			foreach ($argObj in $argObjects) {
				$argName = Add-LongPrefix $argObj.FullName
				if ($argObj.PSIsContainer) {
					if (-not $Files) { $pathArgs[$argName] = $null }
				} elseif ((-not $sep) -and $script:algorithms.ContainsKey($argObj.Extension)) {
					$fileArgs[$argName] = $argObj
				} elseif (-not $Files) {
					$pathArgs[$argName] = $null
				}
			}
		} catch {
			Write-Host ('Path not found: ' + $argRaw) -ForegroundColor Red
			$argErr = $true
		}
	}
	if ($argErr) {
		if ($ErrPause) { Invoke-Pause }
		if (-not ($Files -or $Paths)) { exit 2 }
	}
	if ($fileArgs.Count -gt 0) { $script:files = @($fileArgs.Values) }
	if ($pathArgs.Count -gt 0) { $script:paths = @($pathArgs.Keys) }
}

function Add-LongPrefix {
	param(
		[string]$Path
	)
	if ($Path.StartsWith('\\.\', [System.StringComparison]::Ordinal)) {
		return $Path
	} elseif ($Path.StartsWith('\\?\', [System.StringComparison]::Ordinal)) {
		return $Path
	} elseif ($Path.StartsWith('\\', [System.StringComparison]::Ordinal)) {
		return '\\?\UNC\' + $Path.Substring(2)
	} else {
		return '\\?\' + $Path
	}
}

function Remove-LongPrefix {
	param(
		[string]$Path
	)
	if ($Path.StartsWith('\\.\', [System.StringComparison]::Ordinal)) {
		return $Path
	} elseif ($Path.StartsWith('\\?\UNC\', [System.StringComparison]::OrdinalIgnoreCase)) {
		return '\\' + $Path.Substring(8)
	} elseif ($Path.StartsWith('\\?\', [System.StringComparison]::Ordinal)) {
		return $Path.Substring(4)
	} else {
		return $Path
	}
}

function Get-LongPath {
	param(
		[string]$Path,
		[string]$BaseDir
	)
	if ($script:opt.SystemResolution -or [string]::IsNullOrEmpty($Path)) { return Add-LongPrefix ([System.IO.Path]::GetFullPath($Path)) }
	if ($Path.StartsWith('\\?\', [System.StringComparison]::Ordinal)) { return $Path }
	$normal = Remove-LongPrefix $Path.Replace('/', '\')
	$uncPath = $normal.StartsWith('\\', [System.StringComparison]::Ordinal)
	$normal = $script:regexDupSep.Replace($normal, '\')
	if ($uncPath) {
		$normal = '\' + $normal
		$root = Remove-LongPrefix ([System.IO.Path]::GetPathRoot((Add-LongPrefix $normal)))
		if ($normal -eq $root) { return Add-LongPrefix $root }
		$root = $root.TrimEnd('\') + '\'
		$relative = $normal.Substring($root.Length).TrimStart('\')
	} elseif ($script:regexDrivePath.IsMatch($normal)) {
		$root = (Remove-LongPrefix ([System.IO.Path]::GetPathRoot((Add-LongPrefix $normal)))).TrimEnd('\') + '\'
		if ($normal -eq $root) { return Add-LongPrefix $root }
		if ($normal.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
			$relative = $normal.Substring($root.Length).TrimStart('\')
		} elseif ($normal.StartsWith($root.Substring(0, 2), [System.StringComparison]::OrdinalIgnoreCase)) {
			if ($PSBoundParameters.ContainsKey('BaseDir')) {
				if ($root -eq (Remove-LongPrefix ([System.IO.Path]::GetPathRoot((Add-LongPrefix $BaseDir))))) {
					$current = $BaseDir
				} else {
					$current = [System.IO.Path]::GetFullPath($root.Substring(0, 2) + '.')
				}
			} else {
				$current = [System.IO.Path]::GetFullPath($root.Substring(0, 2) + '.')
			}
			$relative = ([System.IO.Path]::Combine((Remove-LongPrefix $current), $normal.Substring(2))).Substring($root.Length).TrimStart('\')
		}
	} else {
		if ($PSBoundParameters.ContainsKey('BaseDir')) {
			$current = $BaseDir
		} else {
			$current = $script:curDir
		}
		$root = (Remove-LongPrefix ([System.IO.Path]::GetPathRoot((Add-LongPrefix $current)))).TrimEnd('\') + '\'
		if ($normal.StartsWith('\', [System.StringComparison]::Ordinal)) {
			$relative = $normal.TrimStart('\')
		} else {
			$relative = ([System.IO.Path]::Combine((Remove-LongPrefix $current), $normal)).Substring($root.Length).TrimStart('\')
		}
	}
	if (-not $relative) { return Add-LongPrefix $root }
	$segments = [System.Collections.Generic.List[string]]::new()
	foreach ($segm in $relative.Split('\', [System.StringSplitOptions]::RemoveEmptyEntries)) {
		if ($segm -ne '.') {
			if ($segm -eq '..') {
				if ($segments.Count -gt 0) { $segments.RemoveAt($segments.Count - 1) }
			} else {
				$segments.Add($segm)
			}
		}
	}
	$relative = $segments -join '\'
	return Get-LongName (Add-LongPrefix ([System.IO.Path]::Combine($root, $relative)))
}

function Get-LongName {
	param(
		[string]$Path
	)
	if (-not $Path.Contains('~')) { return $Path }
	$buffer = [System.Text.StringBuilder]::new(32767)
	$length = [Win32LongName]::GetLongPathNameW($Path, $buffer, $buffer.Capacity)
	if (($length -gt 0) -and ($length -lt $buffer.Capacity)) { return $buffer.ToString() }
	return $Path
}

function Get-RelativePath {
	param (
		[string]$Path,
		[string]$BaseDir,
		[switch]$Drive,
		[switch]$Nested
	)
	$pathRoot = ([System.IO.Path]::GetPathRoot($Path)).TrimEnd('\')
	if ($Drive) { return '\' + $Path.Substring($pathRoot.Length).TrimStart('\') }
	$baseRoot = ([System.IO.Path]::GetPathRoot($BaseDir)).TrimEnd('\')
	if ($pathRoot -ne $baseRoot) { return $Path }
	$pathSegments = $Path.Substring($pathRoot.Length).Split('\', [System.StringSplitOptions]::RemoveEmptyEntries)
	$baseSegments = $BaseDir.Substring($baseRoot.Length).Split('\', [System.StringSplitOptions]::RemoveEmptyEntries)
	$idx = 0
	while (($idx -lt $baseSegments.Count) -and ($idx -lt $pathSegments.Count) -and ($baseSegments[$idx] -eq $pathSegments[$idx])) { $idx++ }
	$parents = $baseSegments.Count - $idx
	if ($Nested -and ($parents -gt 0)) { return $Path }
	if ($idx -lt $pathSegments.Count) {
		$relative = @('..') * $parents + $pathSegments[$idx..($pathSegments.Count - 1)]
	} else {
		$relative = @('..') * $parents
	}
	if ($relative.Count -eq 0) { return '.' }
	return $relative -join '\'
}

function Get-CurrentEncoding {
	param(
		[string]$Path
	)
	$reader = $null
	try {
		$reader = [System.IO.StreamReader]::new($Path, $script:utf, $true)
		[void]$reader.ReadToEnd()
		return $reader.CurrentEncoding
	} catch [System.Text.DecoderFallbackException] {
		return $script:ansi
	} finally {
		if ($reader) { $reader.Dispose() }
	}
}

function Get-HashValue {
	param(
		[string]$Path,
		[string]$Algorithm
	)
	$stream = $null
	try {
		try {
			$stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::Read)
		} catch {
			try {
				$stream = [System.IO.File]::Open($Path, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Read, [System.IO.FileShare]::ReadWrite)
			} catch {
				Write-Err $_
				return $null
			}
		}
		if ($Algorithm -eq 'CRC32') {
			$result = [System.UInt32]0
			$buffer = [byte[]]::new(65536)
			while (($bytesRead = $stream.Read($buffer, 0, $buffer.Length)) -gt 0) {
				$result = [Win32Crc32]::RtlComputeCrc32($result, $buffer, $bytesRead)
			}
			return $result.ToString('X8')
		} else {
			return (Get-FileHash -InputStream $stream -Algorithm $Algorithm -ErrorAction Stop).Hash.ToLowerInvariant()
		}
	} catch {
		Write-Err $_
		return $null
	} finally {
		if ($stream) { $stream.Dispose() }
	}
}

function Get-EntLine {
	param(
		[string]$Path,
		[string]$Hash,
		[string]$Algorithm
	)
	if ($Algorithm -ne 'CRC32') {
		return $Hash + ' *' + $Path
	} elseif ($Path.TrimStart().StartsWith(';', [System.StringComparison]::Ordinal)) {
		return '.\' + $Path + ' ' + $Hash
	} else {
		return $Path + ' ' + $Hash
	}
}

function Get-NewFiles {
	param(
		[string[]]$Paths
	)
	$newFiles = [ordered]@{}
	$searchErr = @()
	Get-ChildItem -LiteralPath $Paths -File -Recurse -Force -ErrorAction SilentlyContinue -ErrorVariable +searchErr | ForEach-Object { $newFiles[(Add-LongPrefix $_.FullName)] = $null }
	foreach ($err in $searchErr) { Write-Err $err }
	if ($newFiles.Count -gt 0) {
		Write-Log ('Files found: ' + $newFiles.Count)
	} else {
		Write-Log 'Files not found!'
		$script:stat.SearchEmpty++
	}
	return $newFiles
}

function Get-TimeUnit {
	param(
		[Nullable[TimeUnit]]$Unit
	)
	switch ($Unit) {
		([TimeUnit]::Minutes) { return 'minutes' }
		([TimeUnit]::Hours) { return 'hours' }
		([TimeUnit]::Days) { return 'days' }
		([TimeUnit]::Months) { return 'months' }
		([TimeUnit]::Years) { return 'years' }
	}
}

function Get-FileTime {
	param(
		[Nullable[TimeUnit]]$Unit,
		[int]$Time
	)
	if ($Time -le 0) { return $null }
	try {
		switch ($Unit) {
			([TimeUnit]::Minutes) { return $script:start.AddMinutes(-$Time) }
			([TimeUnit]::Hours) { return $script:start.AddHours(-$Time) }
			([TimeUnit]::Days) { return $script:start.AddDays(-$Time) }
			([TimeUnit]::Months) { return $script:start.AddMonths(-$Time) }
			([TimeUnit]::Years) { return $script:start.AddYears(-$Time) }
		}
	} catch {
		return $null
	}
}

function Get-FileMask {
	param(
		[string]$Value,
		[switch]$ErrSkip
	)
	$masks = [ordered]@{}
	foreach ($mask in $Value.Split('|', [System.StringSplitOptions]::RemoveEmptyEntries)) {
		try {
			[void]('' -like $mask)
			$masks[$mask.Replace('/', '\')] = $null
		} catch {
			if (-not $ErrSkip) { throw }
		}
	}
	if ($masks.Count -eq 0) { throw }
	return $masks.Keys
}

function Test-FileExists {
	param(
		[string]$Path
	)
	if ([System.IO.File]::Exists($Path)) { return $true }
	try {
		return -not ([System.IO.File]::GetAttributes($Path) -band [System.IO.FileAttributes]::Directory)
	} catch [System.IO.FileNotFoundException], [System.IO.DirectoryNotFoundException] {
		return $false
	} catch {
		Write-Err $_
	}
	return $null
}

function Test-FileTime {
	param(
		[string]$Path,
		[DateTime]$Time
	)
	try {
		return ([System.IO.File]::GetLastWriteTime($Path) -ge $Time) -or ([System.IO.File]::GetCreationTime($Path) -ge $Time)
	} catch {
		Write-Err $_
	}
	return $false
}

function Test-FileMask {
	param(
		[string]$Path,
		[string[]]$Masks
	)
	$match = $false
	foreach ($mask in $Masks) {
		if ($mask.Contains('\')) {
			$match = (Remove-LongPrefix $Path) -like $mask
		} else {
			$match = [System.IO.Path]::GetFileName($Path) -like $mask
		}
		if ($match) { break }
	}
	return $match
}

function Test-FilePath {
	param(
		[string]$FilePath,
		[string[]]$Paths
	)
	foreach ($path in $Paths) {
		if (($FilePath -eq $path) -or $FilePath.StartsWith($path.TrimEnd('\') + '\', [System.StringComparison]::OrdinalIgnoreCase)) { return $true }
	}
	return $false
}

function Write-Log {
	param(
		[string]$Value,
		[ConsoleColor]$ForegroundColor,
		[DateTime]$Time,
		[switch]$NoHost
	)
	if (-not $NoHost) {
		if ($PSBoundParameters.ContainsKey('ForegroundColor')) {
			Write-Host $Value -ForegroundColor $ForegroundColor
		} else {
			Write-Host $Value
		}
	}
	if ($Value) {
		if (-not $PSBoundParameters.ContainsKey('Time')) { $Time = Get-Date }
		$script:log.Add('[' + $Time.ToString('yyyy-MM-dd HH:mm:ss.fff') + '] ' + $Value)
	} else {
		$script:log.Add('')
	}
}

function Write-Err {
	param(
		[object]$Err
	)
	$errMsg = $null
	if ($Err.Exception -and $Err.Exception.InnerException) { $errMsg = $Err.Exception.InnerException.Message }
	if (-not $errMsg) { $errMsg = $Err.ToString() }
	Write-Log ('Execution error: ' + $errMsg) -ForegroundColor Red
	$script:err++
}

function Invoke-ClearHost {
	if ($script:opt.Batch) {
		Write-Host ''
	} else {
		Clear-Host
	}
}

function Invoke-Pause {
	if (-not $script:opt.Batch) {
		Write-Host ''
		pause
	}
}

$script:start = Get-Date
$script:curDir = Add-LongPrefix $env:CURDIR
$batFile = Add-LongPrefix $env:BATFILE
$script:err = 0
$script:files = @()
$script:paths = @()
Parse-Args $env:CMDARGS -ErrPause
$script:auto = $script:paths.Count -eq 0
if (($script:files.Count -eq 0) -and (-not $script:opt.NoAuto)) {
	$script:files = @(Get-ChildItem -LiteralPath $script:curDir -File -Force -ErrorAction SilentlyContinue | Where-Object { $script:algorithms.ContainsKey($_.Extension) })
}
if ($script:auto -and $script:opt.NoAuto) {
	$script:opt.MissingEntries = $false
	if ($script:opt.VerifyHashes -eq [HashMode]::SearchPaths) { $script:opt.VerifyHashes = [HashMode]::No }
}
if ($script:opt.ShowMenu) {
	Show-Menu
	$script:start = Get-Date
}
if ($script:files.Count -eq 0) {
	Write-Host 'Checksum files not found!' -ForegroundColor Red
	Write-Host 'Supported file formats: .sfv, .md5, .sha1, .sha256, .sha384, .sha512' -ForegroundColor Red
	Invoke-Pause
	exit 1
}
Invoke-ClearHost
$script:log = [System.Collections.Generic.List[string]]::new()
Write-Log 'Check started' -Time $script:start -NoHost
Write-Log '' -NoHost
$regexPatterns = @{
	'.sfv' = [regex]::new('^(.*?)\s+([a-fA-F0-9]{8})$', $script:regexOpt)
	'.md5' = [regex]::new('^([a-fA-F0-9]{32})\s+\*?(.*)$', $script:regexOpt)
	'.sha1' = [regex]::new('^([a-fA-F0-9]{40})\s+\*?(.*)$', $script:regexOpt)
	'.sha256' = [regex]::new('^([a-fA-F0-9]{64})\s+\*?(.*)$', $script:regexOpt)
	'.sha384' = [regex]::new('^([a-fA-F0-9]{96})\s+\*?(.*)$', $script:regexOpt)
	'.sha512' = [regex]::new('^([a-fA-F0-9]{128})\s+\*?(.*)$', $script:regexOpt)
}
$entFileTime = Get-FileTime $script:opt.EntTimeUnit $script:opt.EntTime
$hashFileTime = Get-FileTime $script:opt.HashTimeUnit $script:opt.HashTime
$hashes = @{}
$updObjects = [ordered]@{}
$newFiles = [ordered]@{}
if (($script:opt.MissingEntries -or ($script:opt.VerifyHashes -eq [HashMode]::SearchPaths)) -and (-not $script:auto)) {
	if ($script:paths.Count -eq 1) {
		Write-Log ('Search path: ' + (Remove-LongPrefix $script:paths[0]))
	} else {
		Write-Log 'Search paths:'
		foreach ($path in $script:paths) { Write-Log (Remove-LongPrefix $path) }
	}
	if ($script:opt.MissingEntries) {
		$script:err = 0
		$newFiles = Get-NewFiles $script:paths
		$script:stat.GlobalErr += $script:err
		if ($script:err) { Write-Log ('Execution errors: ' + $script:err) -ForegroundColor Red }
	}
	Write-Log ''
}
foreach ($file in $script:files) {
	$script:err = 0
	$fileName = Add-LongPrefix $file.FullName
	$fileDir = Add-LongPrefix $file.DirectoryName
	$fileExt = $file.Extension
	$fileStat = [PSCustomObject]@{
		Lines = 0
		EntChecked = 0
		LinesSkipped = 0
		DuplicateEntries = 0
		MissingEntries = 0
		MissingFiles = 0
		HashesCalculated = 0
		HashesNotCalculated = 0
		HashMismatches = 0
	}
	$skipStat = $false
	Write-Log ('Checking checksum file: ' + (Remove-LongPrefix $fileName))
	if (($script:opt.MissingEntries -or ($script:opt.VerifyHashes -eq [HashMode]::SearchPaths)) -and $script:auto) {
		$newFiles = [ordered]@{}
		$baseDir = [System.IO.Path]::Combine($fileDir, $file.BaseName)
		if ([System.IO.Directory]::Exists($baseDir)) {
			$script:paths = @($baseDir)
		} else {
			$script:paths = @($fileDir)
		}
		Write-Log ('Search path: ' + (Remove-LongPrefix $script:paths[0]))
		if ($script:opt.MissingEntries) { $newFiles = Get-NewFiles $script:paths }
	}
	$algorithm = $script:algorithms[$fileExt]
	$pattern = $regexPatterns[$fileExt]
	$entries = [ordered]@{}
	$newEntries = [ordered]@{}
	$exists = @{}
	try {
		$encoding = Get-CurrentEncoding $fileName
		foreach ($line in [System.IO.File]::ReadLines($fileName, $encoding)) {
			$fileStat.Lines++
			$ent = $null
			$entPath = $null
			$entHash = $null
			$match = $pattern.Match($line)
			if ($match.Success) {
				if ($algorithm -eq 'CRC32') {
					if (-not $line.TrimStart().StartsWith(';', [System.StringComparison]::Ordinal)) {
						$ent = $match.Groups[1].Value
						$entHash = $match.Groups[2].Value
					}
				} else {
					$entHash = $match.Groups[1].Value
					$ent = $match.Groups[2].Value
				}
			}
			if ($ent) {
				try {
					if ([System.IO.Path]::IsPathRooted($ent)) {
						$entPath = Get-LongPath $ent $fileDir
					} else {
						$entPath = Get-LongPath ([System.IO.Path]::Combine((Remove-LongPrefix $fileDir), $ent))
					}
				} catch {
					Write-Err $_
					Write-Log ('Path error [{0}]: {1}' -f $fileStat.Lines, $ent) -ForegroundColor Red
					$ent = $null
				}
			}
			if ($ent) {
				$fileStat.EntChecked++
				$entKey = $entPath
				$verifyHash = ($script:opt.VerifyHashes -eq [HashMode]::All) -or (($script:opt.VerifyHashes -eq [HashMode]::SearchPaths) -and (Test-FilePath $entPath $script:paths))
				if ($exists.ContainsKey($entPath)) {
					$entExists = $exists[$entPath]
					if ($script:opt.DuplicateEntries) {
						Write-Log ('Duplicate entry [{0}]: {1}' -f $fileStat.Lines, $ent) -ForegroundColor Cyan
						$fileStat.DuplicateEntries++
						$entries.Remove($entKey)
						if (-not $verifyHash) { $verifyHash = $script:opt.VerifyHashes -eq [HashMode]::Duplicates }
						if (-not ($entExists -and $verifyHash)) {
							if (($entExists -eq $false) -and $script:opt.MissingFiles) { continue }
							$entries[$entKey] = $line
							continue
						}
					} else {
						$entKey = '<' + $fileStat.Lines + '>'
					}
				} else {
					$entExists = Test-FileExists $entPath
				}
				if ($entExists) {
					$entLine = $line
					if ($verifyHash) {
						if (($null -ne $hashFileTime) -and (-not (Test-FileTime $entPath $hashFileTime))) { $verifyHash = $false }
						if ($verifyHash -and ($script:opt.HashInclude.Count -gt 0) -and (-not (Test-FileMask $entPath $script:opt.HashInclude))) { $verifyHash = $false }
						if ($verifyHash -and ($script:opt.HashExclude.Count -gt 0) -and (Test-FileMask $entPath $script:opt.HashExclude)) { $verifyHash = $false }
						if ($verifyHash) {
							$hashKey = '<' + $algorithm + '>' + $entPath
							$hash = $hashes[$hashKey]
							if ($null -eq $hash) {
								$hash = Get-HashValue $entPath $algorithm
								if ($null -ne $hash) { $hashes[$hashKey] = $hash }
							}
							if ($null -eq $hash) {
								Write-Log ('Failed to calculate hash [{0}]: {1}' -f $fileStat.Lines, $ent) -ForegroundColor Red
								$fileStat.HashesNotCalculated++
								$entExists = $null
							} else {
								if ($entHash -ne $hash) {
									Write-Log ('Hash mismatch [{0}]: {1}' -f $fileStat.Lines, $ent) -ForegroundColor Red
									$fileStat.HashMismatches++
									$entLine = Get-EntLine $ent $hash $algorithm
								} elseif ($script:opt.HashMatches) {
									Write-Log ('Hash matched [{0}]: {1}' -f $fileStat.Lines, $ent) -ForegroundColor Green
								}
								$fileStat.HashesCalculated++
							}
						}
					}
					$entries[$entKey] = $entLine
				} elseif (($entExists -eq $false) -and $script:opt.MissingFiles) {
					Write-Log ('Missing file [{0}]: {1}' -f $fileStat.Lines, $ent) -ForegroundColor Magenta
					$fileStat.MissingFiles++
				} else {
					$entries[$entKey] = $line
				}
				$exists[$entPath] = $entExists
			} else {
				$entries['<' + $fileStat.Lines + '>'] = $line
			}
		}
		foreach ($entPath in $newFiles.Keys) {
			if ($entries.Contains($entPath)) { continue }
			if (($entPath -eq $fileName) -or ($entPath -eq $batFile)) { continue }
			if (($null -ne $entFileTime) -and (-not (Test-FileTime $entPath $entFileTime))) { continue }
			if (($script:opt.EntInclude.Count -gt 0) -and (-not (Test-FileMask $entPath $script:opt.EntInclude))) { continue }
			if (($script:opt.EntExclude.Count -gt 0) -and (Test-FileMask $entPath $script:opt.EntExclude)) { continue }
			if ($script:opt.NewEntryPaths -eq [PathMode]::Relative) {
				$ent = Remove-LongPrefix (Get-RelativePath $entPath $fileDir)
			} elseif ($script:opt.NewEntryPaths -eq [PathMode]::RelativeNested) {
				$ent = Remove-LongPrefix (Get-RelativePath $entPath $fileDir -Nested)
			} elseif ($script:opt.NewEntryPaths -eq [PathMode]::DriveRelative) {
				$ent = Remove-LongPrefix (Get-RelativePath $entPath $fileDir -Drive)
			} else {
				$ent = Remove-LongPrefix $entPath
			}
			Write-Log ('Missing entry: ' + $ent) -ForegroundColor Yellow
			$fileStat.MissingEntries++
			$newEntries[$entPath] = $ent
		}
	} catch {
		Write-Err $_
		Write-Log 'Failed to check checksum file!' -ForegroundColor Red
		$script:stat.FilesNotChecked++
		$skipStat = $true
	}
	$hasErrors = $false
	$hasWarnings = $false
	if ($script:err) {
		$script:stat.CheckErr += $script:err
		Write-Log ('Execution errors: ' + $script:err) -ForegroundColor Red
	}
	if ($skipStat) {
		Write-Log ''
		continue
	}
	if ($fileStat.EntChecked) {
		Write-Log ('Entries checked: ' + $fileStat.EntChecked)
		$script:stat.EntChecked += $fileStat.EntChecked
	} else {
		Write-Log 'Entries not found in checksum file!' -ForegroundColor Yellow
		$script:stat.FilesEmpty++
		$hasWarnings = $true
	}
	if ($script:opt.MissingEntries -and (($script:auto -and ($newFiles.Count -eq 0)) -or (($script:files.Count -eq 1) -and $script:stat.SearchEmpty))) {
		Write-Log 'Files not found in search paths!' -ForegroundColor Yellow
		$hasWarnings = $true
	}
	$fileStat.LinesSkipped = $fileStat.Lines - $fileStat.EntChecked
	if ($fileStat.LinesSkipped) {
		Write-Log ('Lines skipped: ' + $fileStat.LinesSkipped)
		$script:stat.LinesSkipped += $fileStat.LinesSkipped
	}
	if ($fileStat.DuplicateEntries) {
		Write-Log ('Duplicate entries: ' + $fileStat.DuplicateEntries) -ForegroundColor Cyan
		$script:stat.DuplicateEntries += $fileStat.DuplicateEntries
		$hasErrors = $true
	}
	if ($fileStat.MissingFiles) {
		Write-Log ('Missing files: ' + $fileStat.MissingFiles) -ForegroundColor Magenta
		$script:stat.MissingFiles += $fileStat.MissingFiles
		$hasErrors = $true
	}
	if ($fileStat.MissingEntries) {
		Write-Log ('Missing entries: ' + $fileStat.MissingEntries) -ForegroundColor Yellow
		$script:stat.MissingEntries += $fileStat.MissingEntries
		$hasErrors = $true
	}
	if ($fileStat.HashesCalculated) {
		Write-Log ('Hashes calculated: ' + $fileStat.HashesCalculated)
		$script:stat.HashesCalculated += $fileStat.HashesCalculated
	}
	if ($fileStat.HashesNotCalculated) {
		Write-Log ('Hashes not calculated: ' + $fileStat.HashesNotCalculated) -ForegroundColor Red
		$script:stat.HashesNotCalculated += $fileStat.HashesNotCalculated
	}
	if ($fileStat.HashMismatches) {
		Write-Log ('Hash mismatches: ' + $fileStat.HashMismatches) -ForegroundColor Red
		$script:stat.HashMismatches += $fileStat.HashMismatches
		$hasErrors = $true
	}
	if ($hasErrors -and (-not ($script:opt.Safe -and ($script:err -or $script:stat.GlobalErr)))) {
		$updObjects[$fileName] = [PSCustomObject]@{
			Algorithm = $algorithm
			Encoding = $encoding
			Entries = $entries
			NewEntries = $newEntries
			HashesUpdated = $fileStat.HashMismatches
			EntDeleted = $fileStat.DuplicateEntries + $fileStat.MissingFiles
			EntAdded = 0
			EntNotAdded = 0
		}
	}
	if ($script:err -or $script:stat.GlobalErr) {
		Write-Log 'Checksum file checked with errors!' -ForegroundColor Red
		$script:stat.FilesCheckedErr++
	} else {
		if (-not ($hasErrors -or $hasWarnings)) {
			Write-Log 'Checksum file checked successfully!' -ForegroundColor Green
		}
		$script:stat.FilesChecked++
	}
	Write-Log ''
}
Write-Log 'Check completed!'
$script:stat.CheckErr += $script:stat.GlobalErr
if ($script:files.Count -ne 1) {
	Write-Log ''
	$hasErrors = $false
	$hasWarnings = $false
	if ($script:stat.CheckErr) { Write-Log ('Execution errors: ' + $script:stat.CheckErr) -ForegroundColor Red }
	if ($script:stat.FilesChecked) { Write-Log ('Checksum files checked: ' + $script:stat.FilesChecked) }
	if ($script:stat.FilesCheckedErr) { Write-Log ('Checksum files checked with errors: ' + $script:stat.FilesCheckedErr) -ForegroundColor Red }
	if ($script:stat.FilesNotChecked) { Write-Log ('Not checked checksum files: ' + $script:stat.FilesNotChecked) -ForegroundColor Red }
	if ($script:stat.EntChecked) { Write-Log ('Entries checked: ' + $script:stat.EntChecked) }
	if ($script:stat.FilesEmpty) {
		if ($script:stat.EntChecked) {
			Write-Log ('Entries not found in checksum file: ' + $script:stat.FilesEmpty) -ForegroundColor Yellow
		} else {
			Write-Log 'Entries not found in checksum files!' -ForegroundColor Yellow
		}
		$hasWarnings = $true
	}
	if ($script:stat.SearchEmpty) {
		if ($script:auto) {
			Write-Log ('Files not found in search paths: ' + $script:stat.SearchEmpty) -ForegroundColor Yellow
		} else {
			Write-Log 'Files not found in search paths!' -ForegroundColor Yellow
		}
		$hasWarnings = $true
	}
	if ($script:stat.LinesSkipped) { Write-Log ('Lines skipped: ' + $script:stat.LinesSkipped) }
	if ($script:stat.DuplicateEntries) {
		Write-Log ('Duplicate entries: ' + $script:stat.DuplicateEntries) -ForegroundColor Cyan
		$hasErrors = $true
	}
	if ($script:stat.MissingFiles) {
		Write-Log ('Missing files: ' + $script:stat.MissingFiles) -ForegroundColor Magenta
		$hasErrors = $true
	}
	if ($script:stat.MissingEntries) {
		Write-Log ('Missing entries: ' + $script:stat.MissingEntries) -ForegroundColor Yellow
		$hasErrors = $true
	}
	if ($script:stat.HashesCalculated) { Write-Log ('Hashes calculated: ' + $script:stat.HashesCalculated) }
	if ($script:stat.HashesNotCalculated) { Write-Log ('Hashes not calculated: ' + $script:stat.HashesNotCalculated) -ForegroundColor Red }
	if ($script:stat.HashMismatches) {
		Write-Log ('Hash mismatches: ' + $script:stat.HashMismatches) -ForegroundColor Red
		$hasErrors = $true
	}
	if ($script:stat.CheckErr -or $script:stat.GlobalErr) {
		Write-Log 'Check completed with errors!' -ForegroundColor Red
	} elseif (-not ($hasErrors -or $hasWarnings)) {
		Write-Log 'Check completed successfully!' -ForegroundColor Green
	}
}
$finalPause = $true
if ($updObjects.Count -gt 0) {
	if ($script:opt.UpdateMsg) {
		Write-Host ''
		$ret = $true
		while ($ret) {
			if ($script:stat.CheckErr -or $script:stat.GlobalErr) {
				Write-Host 'Update' -ForegroundColor Red -NoNewline
			} else {
				Write-Host 'Update' -ForegroundColor Green -NoNewline
			}
			Write-Host ' checksum files? (Yes / ' -NoNewline
			Write-Host '[No]' -ForegroundColor Green -NoNewline
			$read = Read-Host ')'
			switch -Regex ($read.Trim()) {
				'^$' {
					$script:opt.Update = $false
					$ret = $false
					break
				}
				'^(y|yes)$' {
					$script:opt.Update = $true
					$ret = $false
					break
				}
				'^(n|no)$' {
					$script:opt.Update = $false
					$ret = $false
					break
				}
			}
		}
		$finalPause = $false
	}
	if ($script:opt.Update) {
		Write-Log ''
		Write-Log 'Update started' -NoHost
		Write-Log '' -NoHost
		foreach ($fileName in $updObjects.Keys) {
			$script:err = 0
			$updObj = $updObjects[$fileName]
			$tempFile = [System.IO.Path]::Combine([System.IO.Path]::GetDirectoryName($fileName), 'Checksum_List_Checker_' + [System.Guid]::NewGuid().ToString('N') + '.tmp')
			$bakIdx = 0
			$bakFile = $fileName + '.bak'
			$bakExist = $false
			$skipStat = $false
			Write-Log ('Updating checksum file: ' + (Remove-LongPrefix $fileName))
			try {
				foreach ($entPath in $updObj.NewEntries.Keys) {
					$ent = $updObj.NewEntries[$entPath]
					$hashKey = '<' + $updObj.Algorithm + '>' + $entPath
					$hash = $hashes[$hashKey]
					if ($null -eq $hash) {
						$hash = Get-HashValue $entPath $updObj.Algorithm
						if ($null -ne $hash) { $hashes[$hashKey] = $hash }
					}
					if ($null -eq $hash) {
						Write-Log ('Failed to calculate hash: ' + $ent) -ForegroundColor Red
						if ($script:opt.Safe) { throw [CustomException]::new('Update aborted!') }
						$updObj.EntNotAdded++
					} else {
						$updObj.Entries[$entPath] = Get-EntLine $ent $hash $updObj.Algorithm
						if ($script:opt.HashMatches) { Write-Log ('Hash calculated: ' + $ent) -ForegroundColor Green }
						$updObj.EntAdded++
					}
				}
				if ($updObj.Encoding.CodePage -eq $script:ansi.CodePage) {
					try {
						foreach ($line in $updObj.Entries.Values) { [void]$updObj.Encoding.GetBytes($line) }
					} catch [System.Text.EncoderFallbackException] {
						$updObj.Encoding = $script:utf
					}
				}
				[System.IO.File]::WriteAllLines($tempFile, $updObj.Entries.Values, $updObj.Encoding)
				while ($true) {
					try {
						[System.IO.File]::Move($fileName, $bakFile)
						$bakExist = $true
						break
					} catch [System.IO.IOException] {
						if ([System.IO.File]::Exists($bakFile)) {
							$bakIdx++
							$bakFile = $fileName + '.bak' + $bakIdx
						} else {
							throw
						}
					}
				}
				Write-Log ('Backup created: ' + (Remove-LongPrefix $bakFile))
				[System.IO.File]::Move($tempFile, $fileName)
			} catch [CustomException] {
				Write-Log $_.Exception.Message -ForegroundColor Red
				$script:stat.FilesNotUpdated++
				$skipStat = $true
			} catch {
				Write-Err $_
				Write-Log 'Failed to update checksum file!' -ForegroundColor Red
				if ($bakExist -and (-not [System.IO.File]::Exists($fileName)) -and [System.IO.File]::Exists($bakFile)) {
					try {
						[System.IO.File]::Move($bakFile, $fileName)
						Write-Log 'File restored from backup!' -ForegroundColor Red
					} catch {
						Write-Err $_
						Write-Log 'File not restored from backup!' -ForegroundColor Red
					}
				}
				$script:stat.FilesNotUpdated++
				$skipStat = $true
			} finally {
				if ([System.IO.File]::Exists($tempFile)) {
					try { [System.IO.File]::Delete($tempFile) } catch {}
				}
			}
			if ($script:err) {
				$script:stat.UpdateErr += $script:err
				Write-Log ('Execution errors: ' + $script:err) -ForegroundColor Red
			}
			if ($skipStat) {
				Write-Log ''
				continue
			}
			if ($updObj.HashesUpdated) {
				Write-Log ('Hashes updated: ' + $updObj.HashesUpdated)
				$script:stat.HashesUpdated += $updObj.HashesUpdated
			}
			if ($updObj.EntDeleted) {
				Write-Log ('Entries deleted: ' + $updObj.EntDeleted)
				$script:stat.EntDeleted += $updObj.EntDeleted
			}
			if ($updObj.EntAdded) {
				Write-Log ('Entries added: ' + $updObj.EntAdded)
				$script:stat.EntAdded += $updObj.EntAdded
			}
			if ($updObj.EntNotAdded) {
				Write-Log ('Entries not added: ' + $updObj.EntNotAdded) -ForegroundColor Red
				$script:stat.EntNotAdded += $updObj.EntNotAdded
			}
			if ($script:err) {
				Write-Log 'Checksum file updated with errors!' -ForegroundColor Red
				$script:stat.FilesUpdatedErr++
			} else {
				Write-Log 'Checksum file updated successfully!' -ForegroundColor Green
				$script:stat.FilesUpdated++
			}
			Write-Log ''
		}
		Write-Log 'Update completed!'
		if ($updObjects.Count -ne 1) {
			Write-Log ''
			if ($script:stat.UpdateErr) { Write-Log ('Execution errors: ' + $script:stat.UpdateErr) -ForegroundColor Red }
			if ($script:stat.FilesUpdated) { Write-Log ('Checksum files updated: ' + $script:stat.FilesUpdated) }
			if ($script:stat.FilesUpdatedErr) { Write-Log ('Checksum files updated with errors: ' + $script:stat.FilesUpdatedErr) -ForegroundColor Red }
			if ($script:stat.FilesNotUpdated) { Write-Log ('Checksum files not updated: ' + $script:stat.FilesNotUpdated) -ForegroundColor Red }
			if ($script:stat.HashesUpdated) { Write-Log ('Hashes updated: ' + $script:stat.HashesUpdated) }
			if ($script:stat.EntDeleted) { Write-Log ('Entries deleted: ' + $script:stat.EntDeleted) }
			if ($script:stat.EntAdded) { Write-Log ('Entries added: ' + $script:stat.EntAdded) }
			if ($script:stat.EntNotAdded) { Write-Log ('Entries not added: ' + $script:stat.EntNotAdded) -ForegroundColor Red }
			if ($script:stat.UpdateErr) {
				Write-Log 'Update completed with errors!' -ForegroundColor Red
			} else {
				Write-Log 'Update completed successfully!' -ForegroundColor Green
			}
		}
		$finalPause = $true
	}
}
if ($script:opt.LogMsg) {
	Write-Host ''
	$ret = $true
	while ($ret) {
		Write-Host 'Save log? (Yes / ' -NoNewline
		Write-Host '[No]' -ForegroundColor Green -NoNewline
		$read = Read-Host ')'
		switch -Regex ($read.Trim()) {
			'^$' {
				$script:opt.Log = $false
				$ret = $false
				break
			}
			'^(y|yes)$' {
				$script:opt.Log = $true
				$ret = $false
				break
			}
			'^(n|no)$' {
				$script:opt.Log = $false
				$ret = $false
				break
			}
		}
	}
	$finalPause = $false
}
$logErr = $false
if ($script:opt.Log) {
	Write-Host ''
	$tempFile = [System.IO.Path]::Combine($script:curDir, 'Check_Log_' + [System.Guid]::NewGuid().ToString('N') + '.tmp')
	$logIdx = 0
	$logName = 'Check_Log_' + $script:start.ToString('yyyy-MM-dd_HH-mm-ss')
	$logFile = [System.IO.Path]::Combine($script:curDir, $logName + '.txt')
	try {
		[System.IO.File]::WriteAllLines($tempFile, $script:log, $script:utf)
		while ($true) {
			try {
				[System.IO.File]::Move($tempFile, $logFile)
				break
			} catch [System.IO.IOException] {
				if ([System.IO.File]::Exists($logFile)) {
					$logIdx++
					$logFile = [System.IO.Path]::Combine($script:curDir, $logName + ' (' + $logIdx + ').txt')
				} else {
					throw
				}
			}
		}
		Write-Host ('Log saved to file: ' + (Remove-LongPrefix $logFile))
	} catch {
		Write-Err $_
		Write-Host 'Failed to save log!' -ForegroundColor Red
		$logErr = $true
	} finally {
		if ([System.IO.File]::Exists($tempFile)) {
			try { [System.IO.File]::Delete($tempFile) } catch {}
		}
	}
	$finalPause = $true
}
if ($finalPause) { Invoke-Pause }
$exit = 0
if ($script:stat.CheckErr) { $exit = $exit -bor 4 }
if ($script:stat.UpdateErr) { $exit = $exit -bor 8 }
if ($script:stat.DuplicateEntries) { $exit = $exit -bor 16 }
if ($script:stat.MissingFiles) { $exit = $exit -bor 32 }
if ($script:stat.MissingEntries) { $exit = $exit -bor 64 }
if ($script:stat.HashMismatches) { $exit = $exit -bor 128 }
if ($script:stat.FilesEmpty) { $exit = $exit -bor 256 }
if ($script:stat.SearchEmpty) { $exit = $exit -bor 512 }
if ($logErr) { $exit = $exit -bor 1024 }
exit $exit
