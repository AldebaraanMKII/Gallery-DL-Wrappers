#region Configuration
########################################################
# --- User-configurable variables ---
$DatabasePath = "$PSScriptRoot\Hitomi.sqlite3"
# path to the gallery-dl executable, can be left as "gallery-dl" if it's in the system PATH
# $GalleryDLPath = "F:\Temp\gallery-dl.exe"
$GalleryDLPath = "gallery-dl"
# path to the gallery-dl json configuration. You can leave this as it is to use the included config.
$GalleryDlConfigLocation = "$PSScriptRoot\GalleryDL.conf"
# this is the base download path
$DownloadPath = "F:\Temp\Downloaders\Hitomi\Downloads"
# Cooldown period in seconds before re-fetching metadata for a URL.
$GalleryDLMetadataCooldownSeconds = 86400
# set to true if you want to run gallery-dl with the --verbose flag. Useful when your encounter red errors and want to make a bug report.
$GalleryDLVerbose = $false
########################################################
# https://codeberg.org/parsley-creature/additional-gallery-dl-extractors
# thanks to Fakku DCMA, a additional step is needed to use Hitomi and Exhentai with gallery-dl.
# git clone the repo above, and then set the path below to the "extractor" folder which is inside the folder that you cloned it into.
$PathToExtractors = "$PSScriptRoot/additional-gallery-dl-extractors/extractor"
########################################################
#Sets PRAGMA default_cache_size. Increases RAM usage but decreases disk I/O. Default for sqlite is 2000 (pages). Set it to negative to use KB instead of pages.
$PRAGMA_default_cache_size = 20000
######################################################################
# if set to true, will use a archive database that will store file information so that it can be skipped next time gallery-dl tries to download the same content
$UseArchiveForDownloads = $true
# Path to the archive file
$DownloadArchivePath = "$PSScriptRoot\Archive_Hitomi.sqlite3"
# $DownloadArchivePath = "$PSScriptRoot\Archive_Hitomi_Favorites.sqlite3"
######################################################################
$MetadataArchiveFolder = "$PSScriptRoot\Metadata_Backups\Hitomi"
# If set to true, creates a 7z archive at the folder above containing the metadata json files before deleting them
# Requires 7zip to be installed and be on PATH
$MetadataArchive = $true
######################################################################
# If set to true, deletes the metadata json files after they are added to the database.
$MetadataDeletion = $true
######################################################################
# these are used to determine the directory and filenames.
# the download directory is a merge of $DownloadPath and $DirectoryVariable.
# Available placeholders for DirectoryVariable and FilenameVariable:
# %gallery_id%, %title%, %title_jpn%, %gallery_type%, %post_date%
# %tags%, %artists%, %group_name%, %parody%, %characters%, %unix_timestamp%
# %language% = english, chinese, japanese
# %lang% = en, zh, jp
# %page_count% = page count
# %label% = the label used in $DirectoryPaths
# %Group_else_Artist% = uses group_name if available, otherwise artists
# Date formatting for %post_date% can be done like this: %post_date_yyyy-MM-dd%
# %num% = file number
# %extension% = file extension
# These %placeholders% will be converted to gallery-dl's {placeholders}.
# use / in $DirectoryVariable to create subdirectories
$DirectoryVariable = "[%Group_else_Artist%]/[%Group_else_Artist%] (%post_date_yyyy-MM-dd%) (%gallery_id%) %title% (%language%)"
$FilenameVariable  = "[%Group_else_Artist%] (%post_date_yyyy-MM-dd%) (%gallery_id%) %title% (%language%) (%num% of %page_count%).%extension%"
# this is the name of the .json file downloaded
$MetadataFilenameVariable = "[%Group_else_Artist%] (%gallery_id%) %title%"
# Maximum amount of characters that a %title% can have. This is to avoid 255 path limits on Windows.
$MaxTitleCharacters = 50
# limit amount of artist names that go into %Group_else_Artist% or %artists%. This is required because some galleries (e.g. comics) have lots of artists.
$MaxArtistNames = 3
######################################################################
# this is for the duplicate and preferred language handling function
# when you run it, the function will mark duplicates in duplicate_or_language_preference column in the database so that you can filter then out
# it will also mark then by preferred language
# e.g.
# $LanguageChoice = "English, Japanese, Korean, Chinese"
# and then you have 4 items in the database of the same thing, different language:
# Doujin A (English)
# Doujin A (Japanese)
# Doujin A (Korean)
# Doujin A (Chinese)
# the script will mark all but Doujin A (English) as duplicate_or_language_preference. If you had:
# $LanguageChoice = "Korean, Japanese, English, Chinese"
# Doujin B (English)
# Doujin B (Japanese)
# it will mark all but Doujin B (Japanese) as duplicate_or_language_preference.
# the other priorities are decensored, page count, tag count and post date (newest) in that order.
# Separate languages by comma
$LanguageChoice = "English, Japanese, Korean, Chinese"
# set this to true to supress most output from this function. It reduces log file size a lot.
$DuplicateSupressOutput = $true
######################################################################
# this does:
# 1. Download the files into a "Chapter" subfolder
# 2. Create a details.json inside the main folder
# 3. Copy the first image from the "Chapter" subfolder to main folder and rename it to cover.{extension}
# 4. Create a comicinfo.xml into the "Chapter" subfolder
# This make the folder compatible with any tachiyomi based application.
$TachiyomiCompatibility = $true
######################################################################
# Add paths to your favorite gallery directories to this list
$FavoriteDirectories = @(
    ,"F:\Temp\Downloaders\Hitomi\Downloads\Processed"
)
######################################################################
# Add paths to directories that you want to rename the contents of.
# Requires $FilenameVariable to have (%num% of %page_count%) otherwise there will be issues with page numbers.
$RenameDirectories = @(
    ,"F:\Temp\Downloaders\Hitomi\Test"
)
######################################################################
#endregion
######################################################################
#region UrlList
######################################################################
# Label, URL
$UrlList = @(
	,@("LABELHERE", "URLHERE")
)
######################################################################
#endregion
######################################################################










