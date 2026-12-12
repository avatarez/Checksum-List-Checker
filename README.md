[![🇬🇧 English](https://img.shields.io/badge/🇬🇧%20English-lightcyan)](README.md) [![🇷🇺 Русский](https://img.shields.io/badge/🇷🇺%20Русский-white)](README.ru.md)

# Checksum List Checker

**Checksum List Checker** checks checksum lists contained in `.sfv` (CRC-32), `.md5`, `.sha1`, `.sha256`, `.sha384`, `.sha512` files for missing files, missing entries, and duplicate entries, with or without verifying existing hashes, and also updates (synchronizes) checksum lists by fixing detected errors and adding entries for new files found in the specified search paths. Hash verification and new entries can be filtered by file name mask and modification time.

The utility is a standalone `.bat` file and requires no installation.

> 💡 This utility was developed by me for personal use. Its primary purpose was to automate integrity checks of my home archive stored on removable hard drives, as well as to quickly add new entries without having to recalculate all the hashes in the checksum files.

## 📖 Usage

### 🚀 Running Without Parameters

When run without parameters (for example, by double-clicking), the utility automatically searches the current directory for checksum files in supported formats.

The search paths for new files are determined automatically for each checksum file found, according to the following rules:

- if a directory with the same name as the checksum file exists in the directory containing the checksum file, that directory is used as the search path;
- if no directory with that name exists, the directory containing the checksum file itself is used as the search path.

### 🖱️ Drag-and-Drop

Files and directories can be dragged directly onto `ChecksumListChecker.bat`. Supported checksum files are automatically added to the list for checking, while directories and other files are specified as search paths.

### 💻 Running from the Command Line

The utility accepts command-line arguments, including paths to files and directories. Files and directories can be specified in any order; the utility automatically determines the checksum files and search paths. When checking multiple checksum files, the specified search paths are applied to all files being checked.

Paths to files and directories can be specified using the `?` and `*` wildcards in the last path component.

If no checksum files or search paths are specified, they are automatically determined according to the rules for running without parameters.

> 💡 This utility is not intended for directly creating new checksum files. There are many faster and more advanced programs for this purpose. However, when processing a manually created empty file, the utility will fill it with a checksum list for files found in the search paths.

## 🖥️ Interface

### 📋 Menu

When the utility is launched, an interactive menu is displayed:

![Menu](assets/menu.png)

The checksum file name and search path are displayed above the menu. When multiple files or paths are specified, their count is shown.

| Menu item                                | Description                                                                                                                                                                                   |
| ---------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `[Start check]`                          | Start checking checksum files. Used by default when the input is empty and `Enter` is pressed.                                                                                                |
| `Check for duplicate entries`            | Set checking for duplicate entries in checksum lists. When updating, all duplicate entries except the last one will be removed. Enabled by default.                                           |
| `Check for missing files`                | Set checking whether the files specified in checksum lists exist. When updating, entries for missing files will be removed. Enabled by default.                                               |
| `Check for missing entries`              | Set checking whether checksum entries exist for files found in search paths. When updating, missing entries for new files will be added to the end of each checksum file. Enabled by default. |
| `Verify hashes (slow)`                   | Set hash verification mode for entries in checksum lists. Disabled by default.                                                                                                                |
| `Filter options`                         | Display filter options menu.                                                                                                                                                                  |
| `Hash verification results`              | Set the display mode for hash verification results. All results are displayed by default.                                                                                                     |
| `New entry paths`                        | Setting the absolute or relative path mode for new entries.                                                                                                                                   |
| `Path resolution`                        | Setting the system or internal path resolution mode. The system mode is selected by default.                                                                                                  |
| `Review checksum files and search paths` | Display a list of all checksum files and search paths being checked. Afterward, prompts the user to create a new list.                                                                        |
| `Exit`                                   | Exit the utility.                                                                                                                                                                             |

Menu item `Verify hashes (slow)` has four modes:

`No` — do not verify hashes. In this mode, a quick check of the file entries will be performed. When updating, existing hashes will not be changed. This mode is selected by default.

`All` — verify hashes for all entries in the checksum lists. In this mode, a slow hash verification will be performed. When updating, existing hashes will be overwritten with newly calculated values.

`Duplicates` — verify hashes only for duplicate entries.

`By search paths` — verify hashes only for entries corresponding to files located in the search paths.

Menu item `New entry paths` has four modes:

`Relative` — creates paths relative to the directory containing the checksum file. Allows navigation to parent directories using `..\`.

`Relative nested` — creates paths relative to the directory containing the checksum file, but only towards nested subdirectories. This mode is selected by default.

`Drive-relative` — creates paths relative to the drive root, without specifying the root name.

`Absolute` — creates full paths to files.

If a relative path cannot be created, a full file path will be created in the new entry.

In the internal path resolution mode, the current drive and directory used to resolve paths specified in checksum lists relative to the current drive root or the current directory of the specified drive are determined by the path to the directory containing the checksum file being checked, rather than by the current directory. Also, in the internal mode trailing dots and spaces in file and directory names are not trimmed.

### 🔍 Filter Options

The utility allows checks for missing entries and hashes to be restricted using the specified filters:

![Filters](assets/filters.png)

| Menu item                | Description                                                                                                                                  |
| ------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `Include file mask`      | Check entries only for files matching the specified mask. No mask is set by default.                                                         |
| `Exclude file mask`      | Check entries only for files that do not match the specified mask. No mask is set by default.                                                |
| `File modification time` | Check entries only for files created or modified within the specified time period before the check starts. No time period is set by default. |
| `[Back to menu]`         | Return to the previous menu. Used by default when the input is empty and `Enter` is pressed.                                                 |

When empty or invalid file masks or file modification time are specified, the filter will be reset.

File name masks are specified using the standard wildcard characters `*`, `?`, `[`, and `]`. The backtick `` ` `` is used to escape wildcard characters. The vertical bar `|` is used as the mask separator. If the mask contains a backslash `\`, it is applied to the full file path.

The menu item `File modification time` allows checking only files that are no older than the specified creation or last write time. The utility ignores the time when a file was renamed or moved from another folder on the same drive.

### 📝 Check Results

During the check, information about detected errors and overall check statistics is displayed:

![Results](assets/results.png)

The line number in the checksum file is specified in square brackets.

If checksum list errors are detected, a prompt to update the files is displayed.

When the operation is complete, the utility will prompt you to save the log to a text file.

## 💻 Command-Line Options

The command-line syntax is as follows:

```cmd
ChecksumListChecker.bat [options, checksum file paths, and search paths in any order] [-- search paths only]
```

| Option                              | Description                                                                                                            |
| ----------------------------------- | ---------------------------------------------------------------------------------------------------------------------- |
| `--`                                | Separator after which all options and paths are interpreted as search paths.                                           |
| `-c`, `--check`                     | Start checksum file checking without displaying the menu or prompting to update checksum files or save the log.        |
| `-u`, `--update`                    | Start checksum file checking and updating without displaying the menu or prompting to save the log.                    |
| `-d`, `--skip-duplicates`           | Disable checking for duplicate entries in checksum lists. This check is enabled by default.                            |
| `-f`, `--skip-missing-files`        | Disable checking whether files specified in checksum lists exist. This check is enabled by default.                    |
| `-e`, `--skip-missing-entries`      | Disable checking whether checksum entries exist for files found in the search paths. This check is enabled by default. |
| `-v`, `--verify-all-hashes`         | Verify hashes for all entries in checksum lists. Hash verification is disabled by default.                             |
| `-t`, `--verify-duplicate-hashes`   | Verify hashes only for duplicate entries.                                                                              |
| `-p`, `--verify-search-path-hashes` | Verify hashes for entries corresponding to files located in the search paths.                                          |
| `-m`, `--mismatches-only`           | Display hash verification results only when hashes do not match. All results are displayed by default.                 |
| `-r`, `--relative-paths`            | Enable relative paths for new entries. Relative paths for subdirectories only are selected by default.                 |
| `-x`, `--drive-relative-paths`      | Enable drive-relative paths for new entries.                                                                           |
| `-a`, `--absolute-paths`            | Enable absolute paths for new entries.                                                                                 |
| `-i`, `--internal-resolution`       | Enable internal path resolution mode. The system mode is selected by default.                                          |
| `-l`, `--save-log`                  | Save the log without prompting for confirmation.                                                                       |
| `-s`, `--safe`                      | Skip updating checksum files that encountered execution errors during checking or updating.                            |
| `-n`, `--no-auto`                   | Disable automatic search for files and paths.                                                                          |
| `-b`, `--batch`                     | Disable screen clearing and pause.                                                                                     |
| `--missing-entries-include=$`       | Check missing entries only for files matching the specified mask, where `$` is the mask value.                         |
| `--missing-entries-exclude=$`       | Check missing entries only for files not matching the specified mask, where `$` is the mask value.                     |
| `--missing-entries-minutes=#`       | Check missing entries only for files no older than the specified time, where `#` is the time value in minutes.         |
| `--missing-entries-hours=#`         | Check missing entries only for files no older than the specified time, where `#` is the time value in hours.           |
| `--missing-entries-days=#`          | Check missing entries only for files no older than the specified time, where `#` is the time value in days.            |
| `--missing-entries-months=#`        | Check missing entries only for files no older than the specified time, where `#` is the time value in months.          |
| `--missing-entries-years=#`         | Check missing entries only for files no older than the specified time, where `#` is the time value in years.           |
| `--hashes-include=$`                | Verify hashes only for files matching the specified mask, where `$` is the mask value.                                 |
| `--hashes-exclude=$`                | Verify hashes only for files not matching the specified mask, where `$` is the mask value.                             |
| `--hashes-minutes=#`                | Verify hashes only for files no older than the specified time, where `#` is the time value in minutes.                 |
| `--hashes-hours=#`                  | Verify hashes only for files no older than the specified time, where `#` is the time value in hours.                   |
| `--hashes-days=#`                   | Verify hashes only for files no older than the specified time, where `#` is the time value in days.                    |
| `--hashes-months=#`                 | Verify hashes only for files no older than the specified time, where `#` is the time value in months.                  |
| `--hashes-years=#`                  | Verify hashes only for files no older than the specified time, where `#` is the time value in years.                   |

### ⚠️ Command-Line Limitations

Paths and options containing spaces or special CMD command-line characters (for example, `|`, `&` and `^`) must be enclosed in quotation marks.

Relative paths are resolved relative to the current directory. When using UNC paths, the full path must be specified, as CMD does not support UNC paths as the current directory.

It is recommended to use a console font that supports Unicode characters.

### 💡 Command-Line Examples

Check the `Movies.sha512` file with automatic search path detection and save the log without displaying the menu:

```cmd
ChecksumListChecker.bat --check --save-log Movies.sha512
```

Hash verification for entries in the `Movies.sha512` and `MoviesOld.sha512` checksum files without displaying the menu:

```cmd
ChecksumListChecker.bat --check --verify-all-hashes Movies.sha512 MoviesOld.sha512
```

Update without adding new entries (only removing duplicates and entries for non-existent files) in the checksum files `Movies.sha512`, `Music.sha512`, and `My Archive.sha512`, without displaying the menu:

```cmd
ChecksumListChecker.bat --update --skip-missing-entries Movies.sha512 Music.sha512 "My Archive.sha512"
```

Only add new entries for `.mkv` and `.avi` files no older than one day from the `NewMovies` directory without removing duplicates or entries for non-existent files from the `Movies.sha512` checksum file, without displaying the menu (short option bundling):

```cmd
ChecksumListChecker.bat -udf --missing-entries-include="*.mkv|*.avi" --missing-entries-days=1 Movies.sha512 NewMovies
```

Updating the hashes of the `Movies.sha512` and `Music.sha512` files themselves in the `My Archive.sha512` file without displaying the menu:

```cmd
ChecksumListChecker.bat --update --verify-search-path-hashes "My Archive.sha512" -- Movies.sha512 Music.sha512
```

### 🚦 Exit Codes

| Code   | Description                                         |
| ------ | --------------------------------------------------- |
| `0`    | No errors.                                          |
| `1`    | Checksum files not found.                           |
| `2`    | Command-line error.                                 |
| `4`    | Execution errors while checking the checksum files. |
| `8`    | Execution errors while updating the checksum files. |
| `16`   | Duplicate entries found.                            |
| `32`   | Missing files found.                                |
| `64`   | Missing entries found.                              |
| `128`  | Hash mismatches found.                              |
| `256`  | Warnings about entries not found in checksum files. |
| `512`  | Warnings about files not found in search paths.     |
| `1024` | Error writing check log file.                       |

Exit codes are bit flags and can be combined when multiple errors occur:

```text
16 + 32 + 64 = 112
```

## ⚙️ Technical Details

The utility is implemented as a standalone `.bat` file with an embedded PowerShell script.

A small part of the BAT file is responsible for launching PowerShell and passing the arguments.

The PowerShell part handles checksum processing and the main logic.

The hash algorithm to be checked is determined by the file extension. For `.sfv` files, the hash is verified using the CRC-32 algorithm via the Windows `ntdll.dll` library.

Checksum files encoded in UTF-8, UTF-16 with BOM, UTF-32 with BOM, and ANSI (the Windows code page set by language settings) are supported.

When checking for missing entries, the checksum file being checked and the `ChecksumListChecker.bat` file itself are ignored.

A backup copy of the checksum file is created before it is updated.

## 💻 Recommended System Requirements

Windows 10 with PowerShell 5.1 and .NET Framework 4.6.2 or later is recommended for running the utility.

## 📄 License

Standard MIT License. License information is available in the LICENSE file.
