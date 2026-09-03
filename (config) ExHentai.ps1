#region Configuration
########################################################
# --- User-configurable variables ---
$DatabasePath = "$PSScriptRoot\ExHentai.sqlite3"
# path to the gallery-dl executable, can be left as "gallery-dl" if it's in the system PATH
# $GalleryDLPath = "F:\Temp\gallery-dl.exe"
$GalleryDLPath = "gallery-dl"
# path to the gallery-dl configuration. You can leave this as it is to use the included config.
$GalleryDlConfigLocation = "$PSScriptRoot\GalleryDL.conf"
#Cookie file path, created using cookies.txt extension
$CookieFilePath = "C:\Users\Antares\Documents\Exhentai cookies.txt"
# this is the base download path
$DownloadPath = "F:\Temp\Downloaders\ExHentai\Downloads"
# $DownloadPath = "L:\Downloads"
# Cooldown period in seconds before re-fetching metadata for a URL.
$GalleryDLMetadataCooldownSeconds = 86400
# set to true if you want to run gallery-dl with the --verbose flag. Useful when your encounter red errors and want to make a bug report.
$GalleryDLVerbose = $false
########################################################
#Sets PRAGMA default_cache_size. Increases RAM usage but decreases disk I/O. Default for sqlite is 2000 (pages). Set it to negative to use KB instead of pages.
$PRAGMA_default_cache_size = 20000
######################################################################
#how many seconds will the script wait for your download quota to reset before trying to download again when hitting a quota limit
$QuotaResetSeconds = 7200
# what to do when the download quota limit is reached while downloading:
# "cooldown" = stop the batch, remember when the limit was hit, and auto-skip future runs that start within $QuotaResetSeconds of that time
# "wait"     = wait $QuotaResetSeconds seconds inside the same run, then retry the current gallery and continue
$QuotaAction = "cooldown"
######################################################################
# if set to true, will use a archive database that will store file information so that it can be skipped next time gallery-dl tries to download the same content
$UseArchiveForDownloads = $true
# Path to the archive file
$DownloadArchivePath = "$PSScriptRoot\Archive_ExHentai.sqlite3"
######################################################################
$MetadataArchiveFolder = "$PSScriptRoot\Metadata_Backups\ExHentai"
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
# %gallery_id%, %token%, %title%, %title_jpn%, %eh_category%, %uploader%, %post_date%, %language%, %lang%, %filesize%, %filecount%, %tags%, %label%
# %artists%, %parody%, %characters%,
# Date formatting for %post_date% can be done like this: %post_date_yyyy-MM-dd%
# %Group_else_Artist% = uses group_name if available, otherwise artists
# %filecount% = total files for the gallery
# %num% = file number
# %extension% = file extension
# These %placeholders% will be converted to gallery-dl's {placeholders}.
# use / in $DirectoryVariable to create subdirectories
$DirectoryVariable = "[%Group_else_Artist%]/[%Group_else_Artist%] (%post_date_yyyy-MM-dd%) (%gallery_id%) %title% (%language%)"
$FilenameVariable  = "[%Group_else_Artist%] (%post_date_yyyy-MM-dd%) (%gallery_id%) %title% (%language%) (%num% of %filecount%).%extension%"
# this is the name of the .json file downloaded
$MetadataFilenameVariable = "[%Group_else_Artist%] (%gallery_id%) %title%"
# Maximum amount of characters that a %title% can have. This is to avoid 255 path limits on Windows.
$MaxTitleCharacters = 50
# limit amount of artist names that go into %Group_else_Artist% or %artists%. This is required because some galleries (e.g. comics) have lots of artists.
$MaxArtistNames = 3
######################################################################
# this does:
# 1. Download the files into a "Chapter" subfolder
# 2. Create a details.json inside the main folder
# 3. Copy the first image from the "Chapter" subfolder to main folder and rename it to cover.{extension}
# 4. Create a comicinfo.xml into the "Chapter" subfolder
# This make the folder compatible with any tachiyomi based application.
$TachiyomiCompatibility = $true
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
# Add paths to your favorite gallery directories to this list
$FavoriteDirectories = @(
    ,"F:\Temp\ExHentai\Favorites"
)
######################################################################
# Add paths to directories that you want to rename the contents of.
# Requires $FilenameVariable to have (%num% of %filecount%) otherwise there will be issues with page numbers.
$RenameDirectories = @(
    ,"F:\Temp\Downloaders\ExHentai\Test"
)
######################################################################
#endregion
######################################################################
#region UrlList
######################################################################
# Label, URL
$UrlList = @(
    ("LabelHere", "URLHERE")		#Categories: Misc
)
######################################################################
#endregion
######################################################################











