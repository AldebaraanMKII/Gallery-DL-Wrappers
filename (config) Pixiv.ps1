#region Configuration
########################################################
# --- User-configurable variables ---
$DatabasePath = "$PSScriptRoot\Pixiv.sqlite3"
# path to the gallery-dl executable, can be left as "gallery-dl" if it's in the system PATH
# $GalleryDLPath = "F:\Temp\gallery-dl.exe"
$GalleryDLPath = "gallery-dl"
# path to the gallery-dl json configuration. You can leave this as it is to use the included config.
$GalleryDlConfigLocation = "$PSScriptRoot\GalleryDL.conf"
# cache database used to store site data
$CacheFilePath = "$PSScriptRoot/Cache.sqlite3"
# Cookie file path, created using cookies.txt extension
$CookieFilePath = "C:\Users\Username\Documents\Pixiv cookies.txt"
# this is the base download path
$DownloadPath = "F:\Temp\Downloaders\Pixiv\Downloads"
# set to true if you want to run gallery-dl with the --verbose flag. Useful when your encounter red errors and want to make a bug report.
$GalleryDLVerbose = $false
########################################################
#Sets PRAGMA default_cache_size. Increases RAM usage but decreases disk I/O. Default for sqlite is 2000 (pages). Set it to negative to use KB instead of pages.
$PRAGMA_default_cache_size = 20000
########################################################
# if set to true, will use a archive database that will store file information so that it can be skipped next time gallery-dl tries to download the same content
$UseArchiveForDownloads = $true
# Path to the archive file
$DownloadArchivePath = "$PSScriptRoot\Archive_Pixiv.sqlite3"
########################################################
# If set to true, post caption (description) will be added to database. Increases database size a lot!
$AddCaptionToDatabase = $false
# If set to true, post tags will be added to database. Increases database size quite a bit.
$AddTagsToDatabase = $true
# Cooldown period in seconds before re-fetching metadata for a user/URL.
$GalleryDLMetadataCooldownSeconds = 86400
######################################################################
$MetadataArchiveFolder = "$PSScriptRoot\Metadata_Backups\Pixiv"
# If set to true, creates a 7z archive at the folder above containing the metadata json files before deleting them
# Requires 7zip to be installed and be on PATH
$MetadataArchive = $true
######################################################################
# If set to true, deletes the metadata json files after they are added to the database.
$MetadataDeletion = $true
######################################################################
# these are used to determine the directory and filenames.
# the directory is a merge of $DownloadPath and $DirectoryVariable.
# Available placeholders for DirectoryVariable and FilenameVariable:
# %post_id%, %title%, %user_name%, %user_id%, %type%, %post_date%, %page_count%, %sanity_level%, %illust_ai_type%, %illust_book_style%, %rating%, %caption%, %unix_timestamp%
# Date formatting for %post_date% can be done like this: %date_yyyy-MM-dd% 
# %num% = file number
# %extension% = file extension
# These %placeholders% will be converted to gallery-dl's {placeholders}.
# use / in $DirectoryVariable to create subdirectories
# $DirectoryVariable = "[%user_name%] (%user_id%)/[%user_name%] (%post_id%) %title% (%date_yyyy-MM-dd%)"
$DirectoryVariable = "[%user_name%] (%user_id%)"
$FilenameVariable  = "[%user_name%] (%post_id%) %title% (%date_yyyy-MM-dd%) (%num% of %page_count%).%extension%"
# this is the name of the .json file downloaded
$MetadataFilenameVariable = "[%user_name%] (%post_id%) %title%"
# Maximum amount of characters that a %title% can have. This is to avoid 255 path limits on Windows.
$MaxTitleCharacters = 50
######################################################################
# this does:
# 1. Download the files into a "$TachiyomiChapterFolderVariable" subfolder (follows the same rules as $DirectoryVariable)
# 2. Create a details.json inside the main folder
# 3. Copy the first image from the "Chapter" subfolder to main folder and rename it to cover.{extension}
# 4. Create a comicinfo.xml into the "Chapter" subfolder
# This make the folder compatible with any tachiyomi based application.
$TachiyomiCompatibility = $false
# folder name for each post when above is true
$TachiyomiChapterFolderVariable = "[%user_name%] (%post_id%) %title% (%date_yyyy-MM-dd%) (%page_count%)"
######################################################################
# If set to true, creates a txt file containing the caption (description) of the post after download
$SaveCaptionTXT = $true
# naming for caption txt
$CaptionTXTFilename = "[%user_name%] (%post_id%) %title%"
######################################################################
# Add paths to your favorite gallery directories to this list
$FavoriteDirectories = @(
    ,"F:\Temp\Pixiv\Favorites"
)
######################################################################
# Add paths to directories that you want to rename the contents of.
# Requires $FilenameVariable to have (%num% of %page_count%) otherwise there will be issues with page numbers.
$RenameDirectories = @(
    ,"F:\Temp\Downloaders\Pixiv\Test"
)
######################################################################
#endregion
######################################################################
#region UrlList
######################################################################
# Username, URL
$UrlList = @(
    ,@("Username", "URLHERE")
)
######################################################################
#endregion
######################################################################

























